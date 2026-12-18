"""One Telegram consumer per bot. Never log the HTTP URL containing the token."""
import asyncio
import hashlib
import hmac
from datetime import timezone
from urllib.parse import urlsplit
import logging
import os

import httpx

MESSAGES = {
    'tier1': 'Tier 1: Emergency alert. Check on the walker now.',
    'tier2': 'Tier 2: Alert widened to 300 m (simulated volunteers).',
    'tier3': 'Tier 3: Alert widened to 500 m (simulated fixed responders).',
    'battery_died': 'Low battery before silence. Please check on the walker. No alarm.',
}


async def join(db, message, *, new_only=False):
    chat = message.get('chat', {})
    text = message.get('text', '')
    if chat.get('type') != 'private' or not text.startswith('/start '):
        return False
    key = hashlib.sha256(text[7:].strip().encode()).digest()
    return await db.fetchval("""
        UPDATE invites i SET chat_id=$2 FROM sessions s
        WHERE i.digest=$1 AND i.session_id=s.id AND s.ended_at IS NULL
        AND (i.chat_id IS NULL OR (NOT $3 AND i.chat_id=$2)) RETURNING true
    """, key, chat['id'], new_only)


def timestamp(value):
    return value.astimezone(timezone.utc).strftime('%d %b %H:%M:%S UTC') if value else 'Unknown'


async def monitor_link(db, digest):
    # Never trust the incoming Host header. The link is read-only and tied to
    # this particular invitation, including its location-sharing choice.
    base = os.getenv('PUBLIC_BASE_URL', '').strip().rstrip('/')
    secret = os.getenv('TELEGRAM_BOT_TOKEN', '')
    if not base or not secret:
        return ''
    try:
        uri = urlsplit(base)
        if uri.scheme != 'https' or not uri.hostname or uri.username or uri.password or uri.path or uri.query or uri.fragment:
            return ''
    except ValueError:
        return ''
    token = hmac.new(secret.encode(), b'guardian-monitor:' + digest, hashlib.sha256).hexdigest()
    await db.execute('UPDATE invites SET monitor_hash=$1 WHERE digest=$2',
                     hashlib.sha256(token.encode()).digest(), digest)
    return f'\nPrivate monitor: {base}/guardian#{token}'


def alert_text(row, kind, link):
    source = 'Phone' if not row['parent_id'] else 'GSM band'
    reason = {
        'button_long':'Long press', 'button_double':'Double press',
        'sos':'In-app SOS', 'duress':'Silent SOS', 'shake':'Shake SOS',
        'help':'Help requested during safety check',
    }.get(row['trigger'], 'Low battery then silence' if kind == 'battery_died' else 'No response after missed heartbeats')
    battery = 'Unknown' if row['battery'] is None else f"{row['battery']}%"
    journey = str(row['parent_id'] or row['id'])[:8]
    return (f"Walk Me Home • {journey}\n{MESSAGES[kind]}\n"
            f"{source} • {reason}\nBattery: {battery}\n"
            f"Last heartbeat: {timestamp(row['last_heartbeat'])}\n"
            f"Event: {timestamp(row['at'])}{link}\n"
            "SMS, 112 and volunteer dispatch are simulated.")


async def deliver(db, send):
    await db.execute("""
        INSERT INTO deliveries(session_id, incident, kind, chat_id)
        SELECT t.session_id,t.incident,t.kind,i.chat_id FROM timeline t
        JOIN sessions s ON s.id=t.session_id JOIN invites i ON i.session_id=coalesce(s.parent_id,s.id)
        WHERE t.kind=ANY($1::text[]) AND i.chat_id IS NOT NULL AND s.ended_at IS NULL
          AND t.incident=s.incident AND s.status IN ('battery_died','tier1','tier2','tier3')
        ON CONFLICT DO NOTHING
    """, list(MESSAGES))
    jobs = await db.fetch("""
        WITH claims AS (
          SELECT d.* FROM deliveries d JOIN sessions s ON d.session_id=s.id
          WHERE sent_at IS NULL AND next_attempt<=now() AND s.ended_at IS NULL
            AND s.incident=d.incident AND s.status IN ('tier1','tier2','tier3','battery_died')
          ORDER BY d.incident,d.kind LIMIT 20 FOR UPDATE OF d SKIP LOCKED
        ) UPDATE deliveries d SET next_attempt=now()+interval '60 seconds' FROM claims c
          WHERE (d.session_id,d.incident,d.kind,d.chat_id)=(c.session_id,c.incident,c.kind,c.chat_id)
          RETURNING d.*
    """)
    for job in sorted(jobs, key=lambda j: j['kind']):
        sid, incident, kind, chat = (job[k] for k in ('session_id','incident','kind','chat_id'))
        row = await db.fetchrow("""
            SELECT s.id,s.parent_id,s.battery,s.last_heartbeat,t.at,i.digest,
              (SELECT kind FROM timeline x WHERE x.session_id=s.id AND x.incident=s.incident
               AND x.kind IN ('button_double','button_long','sos','shake','duress','help')
               ORDER BY x.at DESC LIMIT 1) AS trigger
            FROM sessions s JOIN timeline t ON t.session_id=s.id AND t.incident=s.incident
            JOIN invites i ON i.session_id=coalesce(s.parent_id,s.id)
            WHERE s.id=$1 AND s.incident=$2 AND t.kind=$3 AND i.chat_id=$4
              AND s.status IN ('battery_died','tier1','tier2','tier3')
            ORDER BY i.share_location, i.digest LIMIT 1
        """, sid, incident, kind, chat)
        if not row:
            continue
        link = await monitor_link(db, row['digest'])
        ok = await send(chat, alert_text(row, kind, link))
        await db.execute("""
            UPDATE deliveries SET sent_at=CASE WHEN $5 THEN now() END,
              failed_at=CASE WHEN NOT $5 THEN now() END
            WHERE session_id=$1 AND incident=$2 AND kind=$3 AND chat_id=$4
        """, sid, incident, kind, chat, ok)


async def listen(pool):
    token = os.getenv('TELEGRAM_BOT_TOKEN')
    if not token:
        logging.warning('Telegram disabled. Configure TELEGRAM_BOT_TOKEN in .env.')
        return
    offset = 0
    async with httpx.AsyncClient(timeout=4) as client:
        async def call(method, **data):
            try:
                response = await client.post(f'https://api.telegram.org/bot{token}/{method}', json=data)
                return response.json().get('result') if response.is_success else None
            except (httpx.HTTPError, ValueError):
                return None

        async def send(chat, text):
            return bool(await call('sendMessage', chat_id=chat, text=text,
                                   link_preview_options={'is_disabled': True}))

        while True:
            try:
                for update in await call('getUpdates', offset=offset, limit=10) or []:
                    msg = update.get('message', {})
                    if await join(pool, msg, new_only=True):
                        await send(msg['chat']['id'], 'Joined this Walk Me Home journey. SMS and 112 are simulated.')
                    offset = update['update_id'] + 1
                await deliver(pool, send)
            except Exception:
                logging.warning('Telegram processing failed. Retrying.')
            await asyncio.sleep(2)

"""One Telegram consumer per bot. Never log the HTTP URL containing the token."""
import asyncio
import hashlib
import logging
import os

import httpx

MESSAGES = {
    'tier1': 'Tier 1: Emergency alert. Check on the walker now.',
    'tier2': 'Tier 2: Alert widened to 300 m (simulated volunteers).',
    'tier3': 'Tier 3: Alert widened to 500 m (simulated fixed responders).',
    'battery_died': 'Low battery before silence. Please check on the walker. No alarm.',
}


async def join(db, message):
    chat = message.get('chat', {})
    text = message.get('text', '')
    if chat.get('type') != 'private' or not text.startswith('/start '):
        return False
    key = hashlib.sha256(text[7:].strip().encode()).digest()
    return await db.fetchval("""
        UPDATE invites i SET chat_id=$2 FROM sessions s
        WHERE i.digest=$1 AND i.session_id=s.id AND s.ended_at IS NULL
        AND (i.chat_id IS NULL OR i.chat_id=$2) RETURNING true
    """, key, chat['id'])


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
          ORDER BY d.incident,d.kind LIMIT 20 FOR UPDATE OF d SKIP LOCKED
        ) UPDATE deliveries d SET next_attempt=now()+interval '60 seconds' FROM claims c
          WHERE (d.session_id,d.incident,d.kind,d.chat_id)=(c.session_id,c.incident,c.kind,c.chat_id)
          RETURNING d.*
    """)
    for job in sorted(jobs, key=lambda j: j['kind']):
        sid, incident, kind, chat = (job[k] for k in ('session_id','incident','kind','chat_id'))
        if not await db.fetchval("""
            SELECT EXISTS(SELECT FROM sessions WHERE id=$1 AND incident=$2
             AND status IN ('battery_died','tier1','tier2','tier3'))
        """, sid, incident):
            continue
        parent = await db.fetchval("SELECT parent_id FROM sessions WHERE id=$1",sid)
        source = "Band" if parent else "Phone"
        if await send(chat, f"Walk Me Home • {str(parent or sid)[:8]} • {source}\n{MESSAGES[kind]}\nSMS and 112 are simulated."):
            await db.execute("""
                UPDATE deliveries SET sent_at=now()
                WHERE session_id=$1 AND incident=$2 AND kind=$3 AND chat_id=$4
            """, sid, incident, kind, chat)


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
            return bool(await call('sendMessage', chat_id=chat, text=text))

        while True:
            try:
                for update in await call('getUpdates', offset=offset, limit=10) or []:
                    msg = update.get('message', {})
                    if await join(pool, msg):
                        await send(msg['chat']['id'], 'Joined this Walk Me Home journey. SMS and 112 are simulated.')
                    offset = update['update_id'] + 1
                await deliver(pool, send)
            except Exception:
                logging.warning('Telegram processing failed. Retrying.')
            await asyncio.sleep(2)

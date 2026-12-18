"""Run independently from HTTP. A locked session row is its monitor."""
import asyncio
import logging
import os
import telegram
from datetime import timedelta

import asyncpg

SPEED = int(os.getenv('DEMO_SPEED', '1'))
if SPEED not in (1, 5):
    raise ValueError('DEMO_SPEED must be 1 or 5')

TIERS = (
    (0, 'tier1', 'guardians and simulated 112'),
    (10, 'tier2', 'volunteers within 300 m'),
    (30, 'tier3', 'volunteers within 500 m and fixed responders'),
)


async def emit(db, sid, kind, audience):
    await db.execute("""
        INSERT INTO timeline(session_id, incident, kind, audience)
        SELECT id, incident, $2, $3 FROM sessions WHERE id=$1
        ON CONFLICT DO NOTHING
    """, sid, kind, audience)


async def advance(db, row, now):
    # Call only under FOR UPDATE. An overdue ping must not erase a timeout
    # between worker ticks. Client timestamps never drive a transition.
    sid, status = row['id'], row['status']
    if status == 'watching' and now - row['last_heartbeat'] >= timedelta(seconds=30 / SPEED):
        low = row['battery_low']
        status = 'battery_died' if low else 'confirming'
        await db.execute("""
            UPDATE sessions SET incident=incident+1, status=$2, deadline=$3
            WHERE id=$1
        """, sid, status, None if low else now + timedelta(seconds=60 / SPEED))
        await emit(db, sid, status, 'guardians only' if low else 'walker')
    elif status in ('confirming', 'tier1', 'tier2'):
        start = row['escalated_at'] or row['deadline']
        completed = {'confirming': 0, 'tier1': 1, 'tier2': 2}[status]
        for delay, tier, audience in TIERS[completed:]:
            if now >= start + timedelta(seconds=delay / SPEED):
                await db.execute("""
                    UPDATE sessions SET status=$2, escalated_at=$3 WHERE id=$1
                """, sid, tier, start)
                await emit(db, sid, tier, audience)
                status = tier
    return status


async def tick(db):
    async with db.transaction():
        now = await db.fetchval('SELECT clock_timestamp()')
        rows = await db.fetch("""
            SELECT * FROM sessions WHERE
              (status='watching' AND last_heartbeat <= $1::timestamptz - interval '30 seconds' / $2::float)
              OR status IN ('confirming','tier1','tier2')
            FOR UPDATE SKIP LOCKED
        """, now, SPEED)
        for row in rows:
            await advance(db, row, now)
        await db.execute("""
            INSERT INTO worker_health VALUES (true,clock_timestamp())
            ON CONFLICT(singleton) DO UPDATE SET tick=excluded.tick
        """)


async def monitor():
    async with asyncpg.create_pool(min_size=1, max_size=2) as pool:
        while True:
            try:
                async with pool.acquire() as db:
                    await tick(db)
            except (asyncpg.PostgresError, OSError, TimeoutError):
                logging.exception('Monitor tick failed')
            await asyncio.sleep(1)


async def run():
    async with asyncpg.create_pool(min_size=1,max_size=2) as pool:
        await asyncio.gather(monitor(), telegram.listen(pool))


if __name__ == '__main__':
    asyncio.run(run())

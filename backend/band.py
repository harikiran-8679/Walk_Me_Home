import hashlib
import hmac
import os
import secrets
from uuid import uuid4

from fastapi import HTTPException

from worker import advance, emit, TIERS


def key_for(band_id):
    keys = dict(pair.split('=',1) for pair in os.getenv('BAND_KEYS','').split(',') if pair)
    key = keys.get(band_id, '')
    if len(key) < 32:
        raise HTTPException(401)
    return key


def pairing_code(band_id):
    return hmac.new(key_for(band_id).encode(), b'walk-me-home:pair', hashlib.sha256).hexdigest()[:16]


async def pair(db, sid, band_id, code):
    if not secrets.compare_digest(pairing_code(band_id).encode(),code.encode()):
        raise HTTPException(403)
    created = await db.fetchval("""
        INSERT INTO sessions(id,token_hash,parent_id,band_id)
        SELECT $1,$2,id,$3 FROM sessions WHERE id=$4 AND ended_at IS NULL
        ON CONFLICT DO NOTHING RETURNING true
    """, uuid4(), secrets.token_bytes(32), band_id, sid)
    if not created and not await db.fetchval("""
        SELECT EXISTS(SELECT FROM sessions WHERE parent_id=$1 AND band_id=$2 AND ended_at IS NULL)
    """, sid,band_id):
        raise HTTPException(409)


async def ingest(db, event, eid, key):
    if not secrets.compare_digest(key_for(event.band_id).encode(),key.encode()):
        raise HTTPException(401)
    fresh = await db.fetchval("""
        INSERT INTO band_events(band_id,event_id,payload) VALUES($1,$2,$3)
        ON CONFLICT DO NOTHING RETURNING true
    """, event.band_id,eid,event.model_dump_json())
    if not fresh:
        return {'accepted':True,'duplicate':True}
    row = await db.fetchrow("""
        SELECT * FROM sessions WHERE band_id=$1 AND ended_at IS NULL FOR UPDATE
    """, event.band_id)
    if not row:
        return {'accepted':True,'paired':False}
    now = await db.fetchval('SELECT clock_timestamp()')
    status = await advance(db,row,now)
    sid = row['id']
    fix = event.ts if event.ts.tzinfo and event.ts <= now else None
    update_fix = not row['fix_at'] or (fix is not None and fix >= row['fix_at'])
    await db.execute("""
        UPDATE sessions SET last_heartbeat=$2,battery=$3,battery_low=$4,lat=coalesce($5,lat),lng=coalesce($6,lng),
        fix_at=CASE WHEN $5::float IS NULL THEN fix_at ELSE $8 END,
        simulated=CASE WHEN $5::float IS NULL THEN simulated ELSE $9 END,
        signal=$7,received=received+1,
        status=CASE WHEN status IN ('pending','battery_died') THEN 'watching' ELSE status END
        WHERE id=$1
    """,sid,now,event.battery,event.battery<=10 or event.type=='battery_low',
        event.lat if update_fix else None,event.lng if update_fix else None,event.signal,fix,event.simulated)
    if event.type in ('button_double','button_long') and not status.startswith('tier'):
        await db.execute("""
            UPDATE sessions SET status='tier1',escalated_at=$2,
                incident=incident+CASE WHEN status='confirming' THEN 0 ELSE 1 END
            WHERE id=$1
        """,sid,now)
        await emit(db,sid,event.type,'walker')
        await emit(db,sid,'tier1',TIERS[0][2])
    return {'accepted':True,'paired':True}

import hashlib
import json
import os
import secrets
from contextlib import asynccontextmanager
from datetime import datetime
from typing import Literal
from uuid import UUID

import asyncpg
from fastapi import FastAPI, Header, HTTPException
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, FileResponse
from pydantic import BaseModel, Field

from band import ingest, pair
from worker import advance, emit, TIERS, SPEED


@asynccontextmanager
async def lifespan(app):
    async with asyncpg.create_pool(min_size=1, max_size=8, command_timeout=4) as pool:
        app.state.pool = pool
        yield


app = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)


@app.exception_handler(RequestValidationError)
async def invalid(request, error):
    return JSONResponse({'detail': 'Invalid request'}, status_code=422)


async def ready(db):
    if not await db.fetchval("""
        SELECT EXISTS(SELECT FROM worker_health WHERE tick > clock_timestamp()-interval '6 seconds')
    """):
        raise HTTPException(503, 'Monitor offline')


@app.get('/health')
async def health():
    await ready(app.state.pool)
    return {'status': 'ok', 'speed': SPEED}


class PhoneEvent(BaseModel):
    source: Literal['phone','band'] = 'phone'
    event_id: UUID
    incident: int | None = Field(None, ge=0)
    fix_at: datetime | None = None
    trigger: Literal['sos','shake','duress'] = 'sos'
    type: Literal['start', 'heartbeat', 'confirm', 'help', 'resolve', 'sos', 'end']
    battery: int | None = Field(None, ge=0, le=100)
    battery_low: bool = False
    lat: float | None = Field(None, ge=-90, le=90)
    lng: float | None = Field(None, ge=-180, le=180)


def digest(auth):
    if not auth.startswith('Bearer ') or len(auth) < 50:
        raise HTTPException(401)
    return hashlib.sha256(auth[7:].encode()).digest()


async def snapshot(db, sid, key):
    # Both device states and their delivery counts come from one MVCC snapshot.
    rows = await db.fetch("""
        SELECT s.status,s.last_heartbeat,s.received,s.lat,s.lng,s.battery,s.battery_low,
          s.incident,s.deadline,s.band_id,s.signal,s.simulated,s.fix_at,s.escalated_at,
          (SELECT kind FROM timeline t WHERE t.session_id=s.id AND t.incident=s.incident
            AND kind IN ('button_double','button_long','sos','shake','duress','help')
            ORDER BY at DESC LIMIT 1) AS trigger,
          (SELECT count(DISTINCT chat_id) FROM invites WHERE session_id=p.id) AS subscribers,
          (SELECT count(*) FROM deliveries d WHERE d.session_id=s.id AND d.incident=s.incident
            AND d.kind=s.status AND sent_at IS NOT NULL) AS sent,
          (SELECT count(*) FROM deliveries d WHERE d.session_id=s.id AND d.incident=s.incident
            AND d.kind=s.status AND sent_at IS NULL AND failed_at IS NOT NULL) AS failed,
          statement_timestamp() AS server_time
        FROM sessions p JOIN sessions s ON s.id=p.id OR s.parent_id=p.id
        WHERE p.id=$1 AND p.token_hash=$2 AND p.ended_at IS NULL AND s.ended_at IS NULL
        ORDER BY s.parent_id NULLS FIRST
    """, sid, key)
    if not rows:
        raise HTTPException(404)
    band = dict(rows[1]) if len(rows)>1 else None
    if band:
        band['button'] = band['trigger'] if band['trigger'] in ('button_double','button_long') else None
    return dict(rows[0], speed=SPEED, band=band)


@app.get('/sessions/{sid}')
async def read_session(sid: UUID, authorization: str = Header()):
    await ready(app.state.pool)
    return await snapshot(app.state.pool, sid, digest(authorization))


@app.post('/sessions/{sid}')
async def write_session(sid: UUID, event: PhoneEvent, authorization: str = Header()):
    key = digest(authorization)
    kind = event.type
    if (event.lat is None) != (event.lng is None):
        raise HTTPException(422)
    async with app.state.pool.acquire() as db, db.transaction():
        if kind == 'start':
            await ready(db)
            # Only the first confirmed phone heartbeat arms the worker.
            await db.execute("""
                INSERT INTO sessions(id,token_hash) VALUES($1,$2) ON CONFLICT DO NOTHING
            """, sid, key)
        row = await db.fetchrow("""
            SELECT * FROM sessions WHERE id=$1 AND token_hash=$2 FOR UPDATE
        """, sid, key)
        if not row:
            raise HTTPException(404)
        if row['ended_at']:
            if kind == 'end':
                return {'status': 'ended'}
            raise HTTPException(404)
        fresh = await db.fetchval("""
            INSERT INTO phone_events VALUES($1,$2) ON CONFLICT DO NOTHING RETURNING true
        """, sid, event.event_id)
        if not fresh or kind == 'start':
            return await snapshot(db, sid, key)
        now = await db.fetchval('SELECT clock_timestamp()')
        if kind == 'end':
            await db.execute("UPDATE sessions SET ended_at=$2,status='ended' WHERE parent_id=$1",sid,now)
            await db.execute("""
                UPDATE sessions SET ended_at=$2,status='ended' WHERE id=$1
            """, sid, now)
            return {'status': 'ended'}
        status = await advance(db, row, now)
        if kind in ('help','confirm','resolve') and event.source=='band':
            band = await db.fetchrow("SELECT * FROM sessions WHERE parent_id=$1 FOR UPDATE",sid)
            if not band:
                raise HTTPException(404)
            if event.incident is not None and event.incident != band['incident']:
                raise HTTPException(409, 'Band incident changed')
            current = await advance(db,band,now)
            child = band['id']
            if kind=='help' and current=='confirming':
                await db.execute("UPDATE sessions SET status='tier1',escalated_at=$2 WHERE id=$1",child,now)
                await emit(db,child,'help','walker')
                await emit(db,child,'tier1',TIERS[0][2])
            elif ((kind=='confirm' and current=='confirming') or
                  (kind=='resolve' and current.startswith('tier'))):
                # Re-arm only after another physical band packet. Never invent a fix.
                await db.execute("UPDATE sessions SET status='pending',deadline=NULL,escalated_at=NULL WHERE id=$1",child)
                await emit(db,child,kind,'walker')
            return await snapshot(db,sid,key)
        if kind in ('help','confirm','resolve') and event.incident is not None and event.incident != row['incident']:
            raise HTTPException(409, 'Phone incident changed')
        if kind == 'sos' and not status.startswith('tier'):
            await db.execute('''UPDATE sessions SET status='tier1', escalated_at=$2,
                 incident=incident+CASE WHEN status='confirming' THEN 0 ELSE 1 END
                 WHERE id=$1''',sid,now)
            await emit(db,sid,event.trigger,'walker')
            await emit(db,sid,'tier1',TIERS[0][2])
        elif kind == 'help' and status == 'confirming':
            await db.execute("""
                UPDATE sessions SET status='tier1',escalated_at=$2 WHERE id=$1
            """, sid, now)
            await emit(db, sid, 'help', 'walker')
            await emit(db, sid, 'tier1', TIERS[0][2])
        elif kind in ('heartbeat', 'confirm', 'resolve'):
            # Automatic pings cannot answer a human safety prompt.
            if kind == 'confirm' and status != 'confirming':
                return await snapshot(db, sid, key)
            if kind == 'resolve' and not status.startswith('tier'):
                return await snapshot(db, sid, key)
            reset = status in ('pending', 'battery_died') or kind != 'heartbeat'
            if kind != 'heartbeat':
                await emit(db, sid, kind, 'walker')
            fix = event.fix_at
            if fix and (fix.tzinfo is None or fix > now):
                fix = None
            if row['fix_at'] and (not fix or fix < row['fix_at']):
                event.lat = event.lng = None
            await db.execute("""
                UPDATE sessions SET fix_at=CASE WHEN $5::float IS NULL THEN fix_at ELSE $8 END, received=received+1, last_heartbeat=$2,
                    battery=$3,battery_low=$4,lat=coalesce($5,lat),lng=coalesce($6,lng),
                    status=CASE WHEN $7 THEN 'watching' ELSE status END,
                    deadline=CASE WHEN $7 THEN NULL ELSE deadline END,
                    escalated_at=CASE WHEN $7 THEN NULL ELSE escalated_at END
                WHERE id=$1
            """, sid, now, event.battery, event.battery_low or
                (event.battery is not None and event.battery <= 10),
                event.lat, event.lng, reset, fix)
        return await snapshot(db, sid, key)


class BandEvent(BaseModel):
    band_id: str = Field(min_length=1, max_length=80)
    type: Literal['heartbeat', 'button_double', 'button_long', 'battery_low']
    lat: float = Field(ge=-90, le=90)
    lng: float = Field(ge=-180, le=180)
    battery: int = Field(ge=0, le=100)
    signal: int
    ts: datetime
    simulated: bool = False


@app.post('/band-events')
async def band_event(event: BandEvent, x_api_key: str = Header(),
                     idempotency_key: UUID = Header()):
    async with app.state.pool.acquire() as db, db.transaction():
        return await ingest(db,event,idempotency_key,x_api_key)


class PairRequest(BaseModel):
    band_id: str = Field(min_length=1,max_length=80)
    code: str = Field(min_length=1,max_length=64)


@app.post('/sessions/{sid}/pair')
async def pair_device(sid:UUID, request:PairRequest,authorization:str=Header()):
    async with app.state.pool.acquire() as db, db.transaction():
        if not await db.fetchval("""
            SELECT true FROM sessions WHERE id=$1 AND token_hash=$2 AND ended_at IS NULL FOR UPDATE
        """,sid,digest(authorization)):
            raise HTTPException(404)
        await pair(db,sid,request.band_id,request.code)
        return {'paired':True}


@app.get('/band-simulator')
async def simulator():
    return FileResponse('band_simulator.html',headers={'Cache-Control':'no-store'})


@app.post('/sessions/{sid}/invite')
async def invite(sid: UUID, share_location: bool, authorization: str = Header()):
    await snapshot(app.state.pool, sid, digest(authorization))
    token = secrets.token_urlsafe(32)
    await app.state.pool.execute("""
        INSERT INTO invites(digest,session_id,share_location) VALUES($1,$2,$3)
    """, hashlib.sha256(token.encode()).digest(), sid, share_location)
    return {'token': token, 'bot': os.getenv('TELEGRAM_BOT_USERNAME', '').lstrip('@')}


@app.get('/guardian')
async def guardian_page():
    return FileResponse('guardian.html', headers={'Referrer-Policy':'no-referrer','Cache-Control':'no-store'})


@app.get('/guardian/status')
async def guardian_status(authorization: str = Header()):
    row = await app.state.pool.fetchrow("""
        SELECT s.status,s.battery,s.last_heartbeat,i.share_location,clock_timestamp() AS server_time,
          CASE WHEN i.share_location THEN s.fix_at END AS fix_at,
          CASE WHEN i.share_location THEN b.fix_at END AS band_fix_at,b.simulated AS band_simulated,
          b.status AS band_status,b.battery AS band_battery,b.last_heartbeat AS band_seen,
          CASE WHEN i.share_location THEN b.lat END AS band_lat,
          CASE WHEN i.share_location THEN b.lng END AS band_lng,
          CASE WHEN i.share_location THEN s.lat END AS lat,
          CASE WHEN i.share_location THEN s.lng END AS lng,
          i.chat_id IS NOT NULL AS subscribed,
          (SELECT coalesce(json_agg(json_build_object('kind',kind,'at',at,'source',CASE WHEN session_id=s.id THEN 'phone' ELSE 'band' END)
            ORDER BY at,kind),'[]')::text FROM timeline WHERE session_id IN (s.id,b.id)) AS events
        FROM sessions s JOIN invites i ON s.id=i.session_id LEFT JOIN sessions b ON b.parent_id=s.id
        WHERE (i.digest=$1 OR i.monitor_hash=$1) AND s.ended_at IS NULL
    """, digest(authorization))
    if not row:
        raise HTTPException(404)
    result = dict(row)
    result['events'] = json.loads(result['events'])
    return JSONResponse(json.loads(json.dumps(result,default=str)),headers={'Cache-Control':'no-store'})

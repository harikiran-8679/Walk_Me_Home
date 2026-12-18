import hashlib
import os
import secrets
from contextlib import asynccontextmanager
from datetime import datetime
from typing import Literal
from uuid import UUID

import asyncpg
from fastapi import FastAPI, Header, HTTPException
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

from worker import advance, emit, TIERS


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
    return {'status': 'ok'}


class PhoneEvent(BaseModel):
    event_id: UUID
    type: Literal['start', 'heartbeat', 'confirm', 'help', 'resolve', 'end']
    battery: int | None = Field(None, ge=0, le=100)
    battery_low: bool = False
    lat: float | None = Field(None, ge=-90, le=90)
    lng: float | None = Field(None, ge=-180, le=180)


def digest(auth):
    if not auth.startswith('Bearer ') or len(auth) < 50:
        raise HTTPException(401)
    return hashlib.sha256(auth[7:].encode()).digest()


async def snapshot(db, sid, key):
    row = await db.fetchrow("""
        SELECT status, last_heartbeat, received, lat, lng, battery, battery_low,
               incident, deadline, clock_timestamp() AS server_time
        FROM sessions WHERE id=$1 AND token_hash=$2 AND ended_at IS NULL
    """, sid, key)
    if not row:
        raise HTTPException(404)
    return dict(row)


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
        status = await advance(db, row, now)
        if kind == 'end':
            await db.execute("""
                UPDATE sessions SET ended_at=$2,status='ended' WHERE id=$1
            """, sid, now)
            return {'status': 'ended'}
        if kind == 'help' and status == 'confirming':
            await db.execute("""
                UPDATE sessions SET status='tier1',escalated_at=$2 WHERE id=$1
            """, sid, now)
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
            await db.execute("""
                UPDATE sessions SET received=received+1, last_heartbeat=$2,
                    battery=$3,battery_low=$4,lat=coalesce($5,lat),lng=coalesce($6,lng),
                    status=CASE WHEN $7 THEN 'watching' ELSE status END,
                    deadline=CASE WHEN $7 THEN NULL ELSE deadline END,
                    escalated_at=CASE WHEN $7 THEN NULL ELSE escalated_at END
                WHERE id=$1
            """, sid, now, event.battery, event.battery_low or
                (event.battery is not None and event.battery <= 10),
                event.lat, event.lng, reset)
        return await snapshot(db, sid, key)


class BandEvent(BaseModel):
    band_id: str = Field(min_length=1, max_length=80)
    type: Literal['heartbeat', 'button_double', 'button_long', 'battery_low']
    lat: float = Field(ge=-90, le=90)
    lng: float = Field(ge=-180, le=180)
    battery: int = Field(ge=0, le=100)
    signal: int
    ts: datetime


@app.post('/band-events')
async def band_event(event: BandEvent, x_api_key: str = Header(),
                     idempotency_key: UUID = Header()):
    keys = dict(pair.split('=', 1) for pair in os.getenv('BAND_KEYS', '').split(',') if pair)
    expected = keys.get(event.band_id, '')
    if len(expected) < 32 or not secrets.compare_digest(expected.encode(), x_api_key.encode()):
        raise HTTPException(401)
    await app.state.pool.execute("""
        INSERT INTO band_events(band_id,event_id,payload) VALUES($1,$2,$3)
        ON CONFLICT DO NOTHING
    """, event.band_id, idempotency_key, event.model_dump_json())
    return {'accepted': True}

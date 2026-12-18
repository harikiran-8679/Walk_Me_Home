import asyncio
import secrets
from pathlib import Path
from uuid import uuid4

import asyncpg
from fastapi.testclient import TestClient
import pytest

from api import app
from worker import tick


@pytest.fixture
def client(monkeypatch):
    # All test writes, including synthetic clock shifts, stay in a unique schema.
    schema = 'test_' + uuid4().hex
    async def setup():
        db = await asyncpg.connect()
        await db.execute(f'CREATE SCHEMA {schema}')
        await db.execute(f'SET search_path TO {schema}')
        await db.execute(Path(__file__).with_name('schema.sql').read_text())
        await tick(db)
        await db.close()
    asyncio.run(setup())
    connect = asyncpg.create_pool
    monkeypatch.setattr(asyncpg, 'create_pool', lambda **kw: connect(
        **kw, server_settings={'search_path': schema}))
    try:
        with TestClient(app) as c:
            c.headers['Authorization'] = 'Bearer '+secrets.token_hex(32)
            c.url = '/sessions/'+str(uuid4())
            c.sql = lambda sql: c.portal.call(app.state.pool.fetchval, sql)
            async def step():
                async with app.state.pool.acquire() as db:
                    await tick(db)
            c.tick = lambda: c.portal.call(step)
            c.send_event = lambda kind, **kw: c.post(c.url, json={
                'type': kind, 'event_id': str(uuid4()), **kw})
            assert c.send_event('start').status_code == 200
            yield c
    finally:
        async def cleanup():
            db = await asyncpg.connect()
            await db.execute(f'DROP SCHEMA {schema} CASCADE')
            await db.close()
        asyncio.run(cleanup())


def silence(c, seconds):
    c.sql(f"UPDATE sessions SET last_heartbeat=now()-interval '{seconds} seconds'")
    c.tick()
    return c.get(c.url).json()['status']


def test_rules_and_tiers(client):
    c = client
    c.send_event('heartbeat', battery=80)
    assert silence(c, 28) == 'watching'
    assert silence(c, 30) == 'confirming'
    assert c.send_event('heartbeat').json()['status'] == 'confirming'
    c.sql("UPDATE sessions SET deadline=deadline-interval '58 seconds'")
    c.tick()
    assert c.get(c.url).json()['status'] == 'confirming'
    c.sql("UPDATE sessions SET deadline=deadline-interval '2 seconds'")
    c.tick()
    assert c.send_event('confirm').json()['status'] == 'tier1'
    for delay, tier in [(8,1),(10,2),(28,2),(30,3)]:
        c.sql(f"UPDATE sessions SET escalated_at=now()-interval '{delay} seconds'")
        c.tick()
        assert c.get(c.url).json()['status'] == f'tier{tier}'
    c.tick()
    assert c.sql('SELECT count(*) FROM timeline') == 4
    assert c.send_event('resolve').json()['status'] == 'watching'


@pytest.mark.parametrize('battery,flag', [(10, False), (55, True)])
def test_low_battery(client, battery, flag):
    client.send_event('heartbeat', battery=battery, battery_low=flag)
    assert silence(client, 30) == 'battery_died'
    assert silence(client, 200) == 'battery_died'
    assert client.sql('SELECT count(*) FROM timeline') == 1
    assert client.send_event('heartbeat', battery=80).json()['status'] == 'watching'


def test_confirmation_rearm_and_help(client):
    client.send_event('heartbeat')
    assert silence(client, 31) == 'confirming'
    assert client.send_event('confirm').json()['status'] == 'watching'
    assert silence(client, 31) == 'confirming'
    assert client.send_event('help').json()['status'] == 'tier1'


def test_security_replay_health(client):
    c = client
    assert c.get(c.url, headers={'Authorization':'Bearer '+secrets.token_hex(32)}).status_code == 404
    eid = str(uuid4())
    for _ in range(2):
        assert c.send_event('heartbeat', event_id=eid).json()['received'] == 1
    assert c.send_event('end').is_success
    assert c.get(c.url).status_code == 404
    assert c.send_event('heartbeat').status_code == 404
    c.sql('DELETE FROM worker_health')
    assert c.get('/health').status_code == 503
    c.tick()
    assert c.get('/health').is_success


def test_band(client, monkeypatch):
    key = secrets.token_hex(32)
    monkeypatch.setenv('BAND_KEYS', 'test='+key)
    data = dict(band_id='test',type='heartbeat',lat=17,lng=78,battery=50,
                signal=-60,ts='2026-01-01T00:00:00Z')
    headers = {'Idempotency-Key':str(uuid4()), 'X-API-Key':'invalid'}
    assert client.post('/band-events',json=data,headers=headers).status_code == 401
    headers['X-API-Key'] = key
    for _ in range(2):
        assert client.post('/band-events',json=data,headers=headers).is_success
    assert client.sql('SELECT count(*) FROM band_events') == 1


def test_guardian_privacy_and_expiration(client):
    client.send_event('heartbeat',lat=17,lng=78,battery=44)
    for share in [True,False]:
        token = client.post(client.url+'/invite',params={'share_location':share}).json()['token']
        headers = {'Authorization':'Bearer '+token}
        assert client.get(client.url,headers=headers).status_code==404
        data=client.get('/guardian/status',headers=headers).json()
        assert data['lat']==(17 if share else None)
        assert data['battery']==44
    client.send_event('end')
    assert client.get('/guardian/status',headers=headers).status_code==404


def test_speed_and_telegram(client,monkeypatch):
    import worker
    import telegram
    monkeypatch.setattr(worker,'SPEED',5)
    token=client.post(client.url+'/invite?share_location=true').json()['token']
    sent=[]
    async def process():
        async def send(chat,text):
            sent.append((chat,text))
            return True
        async with app.state.pool.acquire() as db:
            assert await telegram.join(db,{'chat':{'id':42,'type':'private'},'text':'/start '+token})
            await telegram.deliver(db,send)
    client.send_event('heartbeat',battery=60)
    assert silence(client,5)=='watching'
    assert silence(client,6)=='confirming'
    client.sql("UPDATE sessions SET deadline=deadline-interval '12 seconds'")
    client.tick()
    assert client.get(client.url).json()['status']=='tier1'
    client.sql("UPDATE sessions SET escalated_at=now()-interval '6 seconds'")
    client.tick()
    client.portal.call(process)
    client.portal.call(process)
    assert len(sent)==3
    assert all(item[0]==42 for item in sent)
    client.send_event('resolve',battery=6)
    assert silence(client,6)=='battery_died'
    client.portal.call(process)
    assert 'Low battery' in sent[-1][1]


def test_band_journey(client,monkeypatch):
    from band import pairing_code
    key=secrets.token_hex(32)
    monkeypatch.setenv('BAND_KEYS','unit='+key)
    c=client
    c.send_event('heartbeat',battery=80)
    data={'band_id':'unit','code':'bad'}
    assert c.post(c.url+'/pair',json=data).status_code==403
    data['code']=pairing_code('unit')
    assert c.post(c.url+'/pair',json=data).is_success
    token=c.post(c.url+'/invite?share_location=false').json()['token']
    def packet(kind):
        return c.post('/band-events',json=dict(band_id='unit',type=kind,lat=17,lng=78,
             battery=60,signal=-70,ts='2000-01-01T00:00:00Z'),
             headers={'X-API-Key':key,'Idempotency-Key':str(uuid4())}).json()
    assert packet('heartbeat')['paired']
    c.sql("UPDATE sessions SET last_heartbeat=now()-interval '31 seconds' WHERE parent_id IS NOT NULL")
    c.tick()
    status=c.send_event('heartbeat').json()
    assert status['status']=='watching'
    assert status['band']['status']=='confirming'
    assert status['band']['signal']==-70
    c.sql("UPDATE sessions SET deadline=now()-interval '31 seconds' WHERE parent_id IS NOT NULL")
    c.tick()
    assert c.get(c.url).json()['band']['status']=='tier3'
    assert c.send_event('resolve',source='band').json()['band']['status']=='pending'
    packet('button_double')
    assert c.get(c.url).json()['band']['status']=='tier1'
    guardian=c.get('/guardian/status',headers={'Authorization':'Bearer '+token}).json()
    assert guardian['band_lat'] is None
    assert guardian['band_status']=='tier1'
    assert 'button_double' in [ev['kind'] for ev in guardian['events']]
    c.send_event('end')
    assert not packet('button_long')['paired']


def test_live_sos_escalation_and_replay(client):
    client.send_event('heartbeat',battery=90)
    event_id=str(uuid4())
    for _ in range(2):
        assert client.send_event('sos',event_id=event_id).json()['status']=='tier1'
    assert client.sql("SELECT count(*) FROM timeline WHERE kind='tier1'")==1
    assert client.send_event('resolve',battery=90).json()['status']=='watching'

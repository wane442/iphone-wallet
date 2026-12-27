"""Wane Finance: private single-user ledger, existing notification schema."""
import os, re, json, hmac, sqlite3, hashlib, csv, io, uuid
from contextlib import contextmanager
from datetime import datetime
from pathlib import Path
from typing import Literal
from zoneinfo import ZoneInfo
from fastapi import FastAPI, Header, HTTPException, Depends, Request, Query
from fastapi.responses import FileResponse, StreamingResponse
from pydantic import BaseModel, Field, field_validator

KST = ZoneInfo("Asia/Seoul")
ISSUERS = {
    "롯데": ("롯데카드", "롯데카드", "디지로카", "lottecard"),
    "신한": ("신한카드", "신한카드", "신한플레이", "신한 SOL페이", "shinhan"),
    "IBK": ("기업은행", "기업은행", "IBK", "i-ONE Bank", "i-ONE뱅크"),
    "하나": ("하나카드", "하나카드", "하나Pay", "하나은행", "hanacard"),
    "KB": ("KB국민카드", "KB국민카드", "KB Pay", "국민카드", "kbcard"),
    "현대": ("현대카드", "현대카드", "hyundaicard"),
    "삼성": ("삼성카드", "삼성카드", "samsungcard"),
    "우리": ("우리카드", "우리카드", "우리WON카드", "wooricard"),
    "NH": ("NH농협카드", "NH농협카드", "NH pay", "농협카드"),
}
def now(): return datetime.now(KST)
def month_now(): return now().strftime("%Y-%m")
def validate_month(m):
    try:
        if not re.fullmatch(r"\d{4}-\d{2}", m): raise ValueError()
        datetime.strptime(m, "%Y-%m")
        return m
    except ValueError: raise HTTPException(422, "Invalid month")
def resolve_card(app):
    app = app.casefold().strip()
    # Exact app aliases, not merchant/body names; custom aliases override via local config.
    aliases = json.loads(os.getenv("CARD_ALIASES", "{}"))
    for alias, card in aliases.items():
        if app == alias.casefold().strip(): return card
    for card, names in ISSUERS.items():
        if app in [s.casefold() for s in names]: return names[0]
    return None

class Event(BaseModel):
    event_id: uuid.UUID
    device_id: str = Field(default="iphone-main", max_length=80)
    occurred_at: datetime
    app: str = Field(min_length=1, max_length=200)
    sender: str = Field(default="", max_length=200)
    title: str = Field(default="", max_length=1000)
    subtitle: str = Field(default="", max_length=1000)
    body: str = Field(default="", max_length=10000)
    @field_validator("occurred_at")
    @classmethod
    def timezone_required(cls, v):
        if v.tzinfo is None or v.utcoffset() is None: raise ValueError("timezone required")
        return v.astimezone(KST)
class Edit(BaseModel):
    card: str = Field(min_length=1, max_length=100)
    merchant: str = Field(default="미분류", min_length=1, max_length=200)
    amount: int = Field(gt=0, le=100_000_000)
    kind: Literal["approval","refund"] = "approval"
    occurred_at: datetime
    category: str = Field(default="기타", max_length=100)
    @field_validator("occurred_at")
    @classmethod
    def timezone_required(cls, v): return Event.timezone_required(v)
class Manual(Edit):
    event_id: uuid.UUID
class Budget(BaseModel):
    amount: int = Field(ge=0, le=100_000_000)
class Ignore(BaseModel):
    reason: str = Field(default="사용자 제외", max_length=200)

def classify(merchant):
    if re.search(r"군마트|\bPX\b|영외마트", merchant, re.I): return "PX"
    if re.search(r"스타벅스|커피|카페|투썸|메가커피", merchant): return "카페"
    if re.search(r"주유|충전소|택시|철도|버스|주차", merchant): return "교통·주유"
    if re.search(r"GS25|CU\b|세븐일레븐|편의점", merchant, re.I): return "편의점"
    if re.search(r"식당|국밥|치킨|버거|피자|음식|한식", merchant): return "식비"
    return "기타"

def parse(event):
    card = resolve_card(event.app)
    if card is None: return None, "unrecognized_app"
    text = "\n".join([event.title, event.subtitle, event.body])
    if re.search(r"인증번호|OTP|비밀번호|인증코드|승인거절|승인 거절|승인 거부|결제 실패|승인 실패|한도초과|잔액 부족|미승인|취소 불가|취소 요청|취소 가능|혜택 안내|이벤트 안내|청구서|납부 안내|카드대금|결제 예정|이용대금명세서", text, re.I):
        return None, "non_payment"
    kind = "refund" if re.search(r"취소|환불", text) else "approval"
    if not re.search(r"승인|결제|취소|환불", text): return None, "non_payment"
    # Exclude aggregate/balance/discount lines; ambiguous amounts go to manual review.
    candidates = []
    for line in text.splitlines():
        if re.search(r"누적|잔액|한도|청구|할인|포인트|적립|캐시백|예정|잔여", line): continue
        for matched in re.finditer(r"(?<![\d,.])(?:KRW\s*|₩\s*)?([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)\s*원(?![가-힣])", line, re.I):
            candidates.append(int(matched.group(1).replace(",","")))
        # Support currency prefix only when not already followed by 원.
        for matched in re.finditer(r"(?:KRW\s*|₩\s*)([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?![\d,\.])(?!\s*원)", line, re.I):
            candidates.append(int(matched.group(1).replace(",","")))
    candidates = set(candidates)
    if re.search(r"USD|JPY|EUR|CNY|달러|엔화|해외승인|해외 승인", text, re.I):
        return None, "foreign_currency"
    if len(candidates) != 1: return None, "ambiguous_amount"
    amount = candidates.pop()
    if amount <= 0 or amount > 100_000_000: return None, "amount_out_of_range"
    merchant = "미분류"
    for line in text.splitlines():
        m = re.match(r"\s*(?:가맹점|이용처|사용처|상호)\s*[:：]\s*(.+?)\s*$", line)
        if m: merchant = m.group(1)[:200]; break
    return dict(card=card, merchant=merchant, amount=amount, kind=kind, category=classify(merchant)), ""

def db_path(): return Path(os.getenv("FINANCE_DB", "/data/finance.db"))
@contextmanager
def db():
    p = db_path()
    p.parent.mkdir(parents=True, exist_ok=True)
    c = sqlite3.connect(p, timeout=15)
    c.row_factory = sqlite3.Row
    try:
        c.execute("PRAGMA journal_mode=WAL")
        c.execute("PRAGMA synchronous=FULL")
        c.executescript("""
        CREATE TABLE IF NOT EXISTS events(
          event_id TEXT PRIMARY KEY, fingerprint TEXT NOT NULL,
          occurred_at TEXT NOT NULL, month TEXT NOT NULL, app TEXT NOT NULL,
          status TEXT NOT NULL, reason TEXT NOT NULL DEFAULT '',
          raw TEXT NOT NULL DEFAULT '', card TEXT, merchant TEXT,
          amount INTEGER, kind TEXT, category TEXT);
        CREATE INDEX IF NOT EXISTS events_month ON events(month,status);
        CREATE TABLE IF NOT EXISTS budgets(month TEXT PRIMARY KEY, amount INTEGER NOT NULL);
        """)
        yield c
        c.commit()
    except Exception:
        c.rollback(); raise
    finally: c.close()

def signed(r): return r["amount"] * (-1 if r["kind"]=="refund" else 1)
def transaction(r):
    return {k:r[k] for k in ("event_id","occurred_at","card","merchant","amount","kind","category")}
def stats(c,m):
    rows=c.execute("SELECT * FROM events WHERE month=? AND status='booked' ORDER BY occurred_at DESC,event_id DESC",(m,)).fetchall()
    cards={}; cats={}; days={}
    for r in rows:
        n=signed(r)
        for bucket,key in [(cards,r["card"]),(cats,r["category"]),(days,r["occurred_at"][:10])]:
            bucket[key]=bucket.get(key,0)+n
    b=c.execute("SELECT amount FROM budgets WHERE month=?",(m,)).fetchone()
    budget=b[0] if b else int(os.getenv("DEFAULT_BUDGET","1200000"))
    total=sum(cards.values())
    return dict(month=m,total=total,budget=budget,remaining=budget-total,
                today=days.get(now().date().isoformat(),0),
                cards=[dict(name=k,total=v) for k,v in sorted(cards.items(),key=lambda x:-x[1])],
                categories=[dict(name=k,total=v) for k,v in sorted(cats.items(),key=lambda x:-x[1])],
                daily=[dict(name=k,total=v) for k,v in sorted(days.items())],
                review_count=c.execute("SELECT count(*) FROM events WHERE month=? AND status='review'",(m,)).fetchone()[0],
                count=len(rows))

def fingerprint(e): return hashlib.sha256(json.dumps(e,sort_keys=True,ensure_ascii=False).encode()).hexdigest()
def auth(authorization, ingest=False):
    token = authorization.removeprefix("Bearer ") if authorization and authorization.startswith("Bearer ") else ""
    expected = [os.getenv("ADMIN_TOKEN","")]
    if ingest: expected.append(os.getenv("INGEST_TOKEN",""))
    if not any(len(v)>=32 and hmac.compare_digest(v,token) for v in expected): raise HTTPException(401,"Unauthorized")
def admin(authorization: str|None=Header(default=None)): auth(authorization)
def ingest_auth(authorization: str|None=Header(default=None)): auth(authorization,True)

app=FastAPI(title="Wane Finance",version="0.1.0",docs_url=None,redoc_url=None,openapi_url=None)
@app.middleware("http")
async def security(request: Request, call_next):
    if request.method in ("POST","PUT","PATCH"):
        # Reverse proxy additionally limits request body.
        size=request.headers.get("content-length")
        if size and (not size.isdigit() or int(size)>65536):
            from fastapi.responses import JSONResponse
            return JSONResponse({"detail":"Payload too large"},status_code=413)
    response=await call_next(request)
    response.headers["Cache-Control"]="no-store"
    response.headers["X-Content-Type-Options"]="nosniff"
    response.headers["Referrer-Policy"]="no-referrer"
    response.headers["X-Frame-Options"]="DENY"
    response.headers["Content-Security-Policy"]="default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'"
    return response

@app.get("/healthz")
def health():
    with db() as c: c.execute("SELECT 1")
    return {"status":"ok"}
@app.get("/")
def index(): return FileResponse(Path(__file__).parent/"static/index.html")
@app.get("/assets/{asset}")
def assets(asset:str):
    if asset not in ("app.js","style.css"): raise HTTPException(404)
    return FileResponse(Path(__file__).parent/"static"/asset)

@app.post("/v1/events", dependencies=[Depends(ingest_auth)])
def ingest(e:Event):
    eid=str(e.event_id); raw=e.model_dump(mode="json"); fp=fingerprint(raw)
    with db() as c:
        c.execute("BEGIN IMMEDIATE")
        old=c.execute("SELECT * FROM events WHERE event_id=?",(eid,)).fetchone()
        if old:
            if old["fingerprint"]!=fp: raise HTTPException(409,"Event UUID conflict")
            status="duplicate"; row=old
        else:
            parsed,reason=parse(e)
            # Do not retain unrelated or authentication notification content.
            state="booked" if parsed else ("ignored" if reason in ("non_payment","unrecognized_app") else "review")
            fields=parsed or dict(card=resolve_card(e.app),merchant=None,amount=None,kind=None,category=None)
            raw_text=json.dumps(raw,ensure_ascii=False) if state=="review" else ""
            c.execute("""INSERT INTO events(event_id,fingerprint,occurred_at,month,app,status,reason,raw,card,merchant,amount,kind,category)
            VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)""",(eid,fp,e.occurred_at.isoformat(),e.occurred_at.strftime("%Y-%m"),e.app,state,reason,raw_text,*[fields[k] for k in ("card","merchant","amount","kind","category")]))
            row=c.execute("SELECT * FROM events WHERE event_id=?",(eid,)).fetchone()
            status="stored"
        summary=stats(c,month_now())
        tx=transaction(row) if row["status"]=="booked" else None
        return dict(status=status,event_id=eid,entry_status=row["status"],reason=row["reason"],
                    transaction=tx,summary=summary,show_activity=status=="stored" and tx is not None and abs((now()-e.occurred_at).total_seconds())<300)

@app.get("/v1/month", dependencies=[Depends(admin)])
def get_month(month:str=Query(default="")):
    m=validate_month(month or month_now())
    with db() as c:
        s=stats(c,m)
        tx=[transaction(r) for r in c.execute("SELECT * FROM events WHERE month=? AND status='booked' ORDER BY occurred_at DESC,event_id DESC",(m,))]
        review=[{k:r[k] for k in ("event_id","occurred_at","app","reason","raw")} for r in c.execute("SELECT * FROM events WHERE month=? AND status='review' ORDER BY occurred_at DESC",(m,))]
        return dict(summary=s,transactions=tx,review=review)

@app.post("/v1/manual", dependencies=[Depends(admin)])
def manual(e:Manual):
    eid=str(e.event_id); fp=fingerprint(e.model_dump(mode="json"))
    with db() as c:
        c.execute("BEGIN IMMEDIATE")
        old=c.execute("SELECT * FROM events WHERE event_id=?",(eid,)).fetchone()
        if old:
            if old["fingerprint"]!=fp: raise HTTPException(409,"Event UUID conflict")
            return {"status":"duplicate","event_id":eid}
        c.execute("""INSERT INTO events(event_id,fingerprint,occurred_at,month,app,status,card,merchant,amount,kind,category)
        VALUES(?,?,?,?,?,'booked',?,?,?,?,?)""",(eid,fp,e.occurred_at.isoformat(),e.occurred_at.strftime("%Y-%m"),"manual",e.card,e.merchant,e.amount,e.kind,e.category))
        return {"status":"stored","event_id":eid}

@app.put("/v1/entries/{eid}", dependencies=[Depends(admin)])
def edit(eid:uuid.UUID,e:Edit):
    with db() as c:
        r=c.execute("UPDATE events SET status='booked',reason='',raw='',occurred_at=?,month=?,card=?,merchant=?,amount=?,kind=?,category=? WHERE event_id=?",(e.occurred_at.isoformat(),e.occurred_at.strftime("%Y-%m"),e.card,e.merchant,e.amount,e.kind,e.category,str(eid)))
        if r.rowcount!=1: raise HTTPException(404)
    return {"status":"updated"}
@app.post("/v1/entries/{eid}/ignore", dependencies=[Depends(admin)])
def ignore(eid:uuid.UUID,e:Ignore):
    with db() as c:
        r=c.execute("UPDATE events SET status='ignored',reason=?,raw='' WHERE event_id=?",(e.reason,str(eid)))
        if r.rowcount!=1: raise HTTPException(404)
    return {"status":"ignored"}
@app.put("/v1/budget/{month}",dependencies=[Depends(admin)])
def budget(month:str,b:Budget):
    m=validate_month(month)
    with db() as c: c.execute("INSERT INTO budgets VALUES(?,?) ON CONFLICT(month) DO UPDATE SET amount=excluded.amount",(m,b.amount))
    return {"status":"updated"}
@app.get("/v1/export",dependencies=[Depends(admin)])
def export(month:str):
    m=validate_month(month)
    with db() as c:
        f=io.StringIO(); w=csv.writer(f); w.writerow(["event_id","occurred_at","card","merchant","amount","kind","category"])
        def safe(s): return "'"+s if isinstance(s,str) and s.startswith(("=","+","-","@","\t","\r")) else s
        for r in c.execute("SELECT * FROM events WHERE month=? AND status='booked' ORDER BY occurred_at",(m,)):
            w.writerow([safe(v) for v in transaction(r).values()])
    return StreamingResponse(iter(["\ufeff"+f.getvalue()]),media_type="text/csv; charset=utf-8",headers={"Content-Disposition":f'attachment; filename="finance-{m}.csv"'})

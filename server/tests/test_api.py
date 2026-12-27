import os, sys, tempfile, unittest, uuid
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo
from fastapi.testclient import TestClient
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from app import app

class LedgerTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.env=os.environ.copy()
        os.environ.update(FINANCE_DB=str(Path(self.tmp.name)/"ledger.db"),ADMIN_TOKEN="a"*48,INGEST_TOKEN="i"*48,DEFAULT_BUDGET="1200000",CARD_ALIASES="{}")
        self.admin={"Authorization":"Bearer "+"a"*48}
        self.ingest={"Authorization":"Bearer "+"i"*48}
        self.client=TestClient(app)
        self.date=datetime.now(ZoneInfo("Asia/Seoul"))
        self.month=self.date.strftime("%Y-%m")
    def tearDown(self):
        self.client.close()
        self.tmp.cleanup()
        os.environ.clear();os.environ.update(self.env)
    def event(self, **kw):
        e={"event_id":str(uuid.uuid4()),"occurred_at":self.date.isoformat(),"app":"롯데카드","title":"카드 승인","body":"12,500원\n가맹점: 스타벅스\n누적 100,000원"}
        e.update(kw);return e
    def post(self,e):
        r=self.client.post("/v1/events",json=e,headers=self.ingest)
        self.assertEqual(r.status_code,200,r.text);return r.json()
    def get(self):
        return self.client.get("/v1/month",params={"month":self.month},headers=self.admin).json()
    def test_auth(self):
        self.assertEqual(self.client.post("/v1/events",json=self.event()).status_code,401)
        self.assertEqual(self.client.get("/v1/month",headers=self.ingest).status_code,401)
        self.assertEqual(self.client.get("/v1/month",headers=self.admin).status_code,200)
    def test_approval_duplicate_conflict(self):
        event=self.event()
        x=self.post(event)
        self.assertEqual(x["transaction"]["amount"],12500)
        self.assertEqual(x["summary"]["total"],12500)
        self.assertTrue(x["show_activity"])
        self.assertEqual(self.post(event)["status"],"duplicate")
        self.assertFalse(self.post(event)["show_activity"])
        event["body"]="1,000원 승인"
        self.assertEqual(self.client.post("/v1/events",json=event,headers=self.ingest).status_code,409)
        self.assertEqual(self.get()["summary"]["count"],1)
    def test_refund_and_cards(self):
        self.post(self.event())
        self.post(self.event(app="기업은행",body="승인 32,000원\n가맹점: 군마트 PX"))
        self.post(self.event(title="승인 취소",body="12,500원\n가맹점: 스타벅스"))
        s=self.get()["summary"]
        self.assertEqual(s["total"],32000);self.assertEqual(s["remaining"],1168000)
        self.assertIn({"name":"PX","total":32000},s["categories"])
    def test_review_and_sensitive(self):
        self.assertEqual(self.post(self.event(body="1,000원, 2,000원"))["entry_status"],"review")
        self.assertEqual(self.post(self.event(body="승인 USD 15.00"))["entry_status"],"review")
        self.assertEqual(self.post(self.event(body="인증번호 123456"))["entry_status"],"ignored")
        self.assertEqual(self.post(self.event(app="Telegram"))["entry_status"],"ignored")
        result=self.get()
        self.assertEqual(result["summary"]["total"],0)
        self.assertEqual(len(result["review"]),2)
        self.assertNotIn("123456",str(result))
    def test_edit_ignore_budget_export(self):
        e=self.event(body="1,000원, 2,000원");self.post(e)
        edit=dict(card="롯데카드",merchant="마트",amount=1000,kind="approval",occurred_at=self.date.isoformat(),category="기타")
        self.assertEqual(self.client.put("/v1/entries/"+e["event_id"],json=edit,headers=self.admin).status_code,200)
        self.assertEqual(self.get()["summary"]["total"],1000)
        self.assertEqual(self.client.put("/v1/budget/"+self.month,json={"amount":10000},headers=self.admin).status_code,200)
        self.assertEqual(self.get()["summary"]["remaining"],9000)
        self.assertIn("마트",self.client.get("/v1/export",params={"month":self.month},headers=self.admin).text)
        self.assertEqual(self.client.post("/v1/entries/"+e["event_id"]+"/ignore",json={},headers=self.admin).status_code,200)
        self.assertEqual(self.get()["summary"]["total"],0)
        self.assertEqual(self.post(e)["entry_status"],"ignored")
    def test_manual_and_month_boundary(self):
        e=dict(event_id=str(uuid.uuid4()), card="신한카드",merchant="식당",amount=9000,kind="approval",occurred_at="2026-11-30T15:01:00Z",category="식비")
        self.assertEqual(self.client.post("/v1/manual",json=e,headers=self.admin).status_code,200)
        self.assertEqual(self.client.post("/v1/manual",json=e,headers=self.admin).json()["status"],"duplicate")
        s=self.client.get("/v1/month",params={"month":"2026-12"},headers=self.admin).json()["summary"]
        self.assertEqual(s["total"],9000)
        self.assertEqual(self.client.get("/v1/month",params={"month":"2026-11"},headers=self.admin).json()["summary"]["total"],0)
    def test_validation_and_assets(self):
        self.assertEqual(self.client.post("/v1/events",json=self.event(occurred_at="2026-11-30T15:01:00"),headers=self.ingest).status_code,422)
        self.assertEqual(self.client.get("/v1/month?month=2026-13",headers=self.admin).status_code,422)
        self.assertEqual(self.client.get("/").status_code,200)
        self.assertEqual(self.client.get("/assets/app.js").status_code,200)
        self.assertEqual(self.client.get("/assets/.env").status_code,404)
    def test_krw_symbol(self):
        self.assertEqual(self.post(self.event(body="승인 ₩12,500원"))["transaction"]["amount"],12500)
        self.assertEqual(self.post(self.event(body="승인 KRW 2500"))["transaction"]["amount"],2500)
if __name__=="__main__": unittest.main()

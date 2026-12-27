"use strict";
const $=id=>document.getElementById(id);
let token=sessionStorage.getItem("finance-token")||"", editing=null, current=null;
const money=n=>new Intl.NumberFormat("ko-KR").format(n)+"원";
const kst=d=>new Date(d.getTime()+9*3600000).toISOString().slice(0,16);
$("month").value=kst(new Date()).slice(0,7);
function msg(t){$("status").textContent=t}
async function api(path,method="GET",body){
 const r=await fetch(path,{method,headers:{Authorization:"Bearer "+token,...(body?{"Content-Type":"application/json"}:{})},body:body?JSON.stringify(body):undefined,cache:"no-store"});
 if(r.status===401){logout();throw new Error("인증키를 확인하세요.")}
 if(!r.ok)throw new Error("요청 실패 ("+r.status+")");
 return r;
}
function el(tag,txt,cls){const n=document.createElement(tag);if(txt!==undefined)n.textContent=txt;if(cls)n.className=cls;return n}
function empty(node,label){node.replaceChildren(el("p",label,"empty"))}
function bars(node,arr,total){node.replaceChildren();if(!arr.length)return empty(node,"아직 기록이 없습니다.");
 for(const x of arr){const box=el("div",undefined,"bar");const row=el("div",undefined,"toolbar");row.append(el("span",x.name),el("b",money(x.total)));let p=el("progress");p.max=100;p.value=total>0?Math.max(0,Math.min(100,x.total/total*100)):0;box.append(row,p);node.append(box)}
}
function button(text,fn){let b=el("button",text);b.type="button";b.onclick=fn;return b}
async function load(){
 try{const r=await api("/v1/month?month="+encodeURIComponent($("month").value));current=await r.json();const s=current.summary;
 $("login").hidden=true;$("dashboard").hidden=false;$("logout").hidden=false;
 $("total").textContent=money(s.total);$("today").textContent=money(s.today);$("remaining").textContent=money(s.remaining);$("count").textContent=s.count+"건";$("budgetText").textContent="월 예산 "+money(s.budget);$("progress").value=s.budget>0?Math.max(0,Math.min(100,s.total/s.budget*100)):0;
 bars($("cards"),s.cards,s.total);bars($("categories"),s.categories,s.total);
 const t=$("transactions");t.replaceChildren();if(!current.transactions.length)empty(t,"거래 내역이 없습니다.");
 for(const x of current.transactions){let row=el("div",undefined,"entry"), info=el("div");info.append(el("b",x.merchant),el("small",x.card+" · "+x.occurred_at.slice(0,16).replace("T"," ")+" · "+x.category));row.append(info,el("span",(x.kind==="refund"?"+":"−")+money(x.amount),"amount "+(x.kind==="refund"?"refund":"")),button("수정",()=>openEditor(x)),button("제외",()=>remove(x)));t.append(row)}
 const v=$("reviews");v.replaceChildren();$("reviewCount").textContent=s.review_count+"건";if(!current.review.length)empty(v,"확인할 알림이 없습니다.");
 for(const x of current.review){let row=el("div",undefined,"review");row.append(el("b",x.app+" · "+x.reason));let pre=el("p",x.raw,"raw");row.append(pre,button("기록하기",()=>openEditor({...x,card:x.app,merchant:"미분류",amount:"",category:"기타",kind:"approval"})),button("제외",()=>remove(x)));v.append(row)}msg("동기화 완료");
 }catch(e){msg(e.message)}
}
function logout(){token="";sessionStorage.removeItem("finance-token");$("dashboard").hidden=true;$("login").hidden=false;$("logout").hidden=true;$("token").value="";current=null;["transactions","reviews","cards","categories"].forEach(id=>$(id).replaceChildren());}
$("loginForm").onsubmit=e=>{e.preventDefault();token=$("token").value;sessionStorage.setItem("finance-token",token);load()};
$("logout").onclick=logout;$("refresh").onclick=load;$("month").onchange=load;
function openEditor(x){editing=x?.event_id||null;$("editTitle").textContent=editing?"거래 수정":"수동 등록";$("card").value=x?.card||"롯데카드";$("merchant").value=x?.merchant||"";$("amount").value=x?.amount||"";$("kind").value=x?.kind||"approval";$("date").value=x?.occurred_at?.slice(0,16)||kst(new Date());$("category").value=x?.category||"기타";$("editor").showModal()}
$("add").onclick=()=>openEditor(null);$("closeEdit").onclick=()=>$("editor").close();
$("editForm").onsubmit=async e=>{e.preventDefault();let body={card:$("card").value,merchant:$("merchant").value,amount:Number($("amount").value),kind:$("kind").value,occurred_at:$("date").value+":00+09:00",category:$("category").value};try{if(editing)await api("/v1/entries/"+editing,"PUT",body);else{body.event_id=crypto.randomUUID();await api("/v1/manual","POST",body)}$("editor").close();await load()}catch(e){msg(e.message)}};
async function remove(x){if(!confirm("이 거래를 지출 집계에서 제외할까요?"))return;try{await api("/v1/entries/"+x.event_id+"/ignore","POST",{reason:"사용자 제외"});await load()}catch(e){msg(e.message)}}
$("editBudget").onclick=async()=>{let v=prompt("월 예산 (원)",current?.summary.budget);if(v===null)return;if(!/^\d+$/.test(v))return msg("숫자를 입력하세요.");try{await api("/v1/budget/"+$("month").value,"PUT",{amount:Number(v)});await load()}catch(e){msg(e.message)}};
$("export").onclick=async()=>{try{let r=await api("/v1/export?month="+$("month").value);let u=URL.createObjectURL(await r.blob());let a=document.createElement("a");a.href=u;a.download="finance-"+$("month").value+".csv";a.click();setTimeout(()=>URL.revokeObjectURL(u),1000)}catch(e){msg(e.message)}};
if(token)load();

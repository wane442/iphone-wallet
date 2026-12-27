import SwiftUI
import AppIntents
import Charts
import UIKit

@MainActor
final class Ledger: ObservableObject {
    @Published var base = UserDefaults.standard.string(forKey:"server") ?? ""
    @Published var month = koreanMonth()
    @Published var data: MonthData?
    @Published var status = "서버를 연결해 주세요."
    @Published var loading = false
    @Published var cached = false
    var api: FinanceAPI { FinanceAPI(base:base,token:Secrets.read()) }
    var configured:Bool { !base.isEmpty && !Secrets.read().isEmpty }
    private func cacheURL(_ month:String)->URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("ledger-"+month+".json")
    }
    func configure(base:String,token:String) throws {
        let value=base.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let u=URLComponents(string:value),u.scheme=="https",u.host != nil,u.user == nil,u.password == nil,u.query == nil,u.fragment == nil,(u.path.isEmpty || u.path=="/"),token.count>=32 else {throw APIError.invalidURL}
        try Secrets.save(token)
        if self.base != value {
            let directory=cacheURL(month).deletingLastPathComponent()
            for file in (try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)) ?? [] where file.lastPathComponent.hasPrefix("ledger-") {try? FileManager.default.removeItem(at:file)}
            data=nil
        }
        self.base=value; UserDefaults.standard.set(value,forKey:"server")
    }
    func refresh() async {
        guard configured else {status="설정에서 서버 주소와 관리자 인증키를 입력하세요.";return}
        guard !loading else {return}
        let requested=month
        loading=true
        defer{loading=false}
        if let bytes=try? Data(contentsOf:cacheURL(requested)),let local=try? JSONDecoder().decode(MonthData.self,from:bytes) {
            data=local;cached=true
        } else if data?.summary.month != requested {data=nil}
        do {
            let result=try await api.load(month:requested)
            guard requested==month else{return}
            data=result;cached=false;status="동기화 완료"
            let path=cacheURL(requested)
            try FileManager.default.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
            var cache=path
            let safe=MonthData(summary:result.summary,transactions:result.transactions,review:[])
            try JSONEncoder().encode(safe).write(to:path,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            var values=URLResourceValues();values.isExcludedFromBackup=true;try? cache.setResourceValues(values)
        } catch {
            if let apiError = error as? APIError, case .unauthorized = apiError {data=nil;cached=false}
            status=error.localizedDescription
        }
    }
    func changeMonth(_ delta:Int) {
        guard !loading else{return}
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(identifier:"Asia/Seoul");f.dateFormat="yyyy-MM"
        if let d=f.date(from:month),let next=Calendar(identifier:.gregorian).date(byAdding:.month,value:delta,to:d){month=f.string(from:next);Task{await refresh()}}
    }
    func deleteCache() {
        let dir=cacheURL(month).deletingLastPathComponent()
        for url in (try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)) ?? [] where url.lastPathComponent.hasPrefix("ledger-"){try? FileManager.default.removeItem(at:url)}
        data=nil;cached=false
    }
}
@main
struct WaneFinanceApp: App {
    init() { FinanceShortcuts.updateAppShortcutParameters() }
    @StateObject private var ledger=Ledger()
    @Environment(\.scenePhase) private var phase
    var body:some Scene {
        WindowGroup {
            RootView().environmentObject(ledger)
                .task { await SpendActivity.endExpired();await ledger.refresh() }
                .onChange(of:phase) { _,value in if value == .active {Task{await SpendActivity.endExpired();await ledger.refresh()}} }
        }
    }
}
struct RootView:View {
    var body:some View {
        TabView {
            NavigationStack{HomeView()}.tabItem{Label("홈",systemImage:"house")}
            NavigationStack{TransactionsView()}.tabItem{Label("거래",systemImage:"list.bullet.rectangle")}
            NavigationStack{StatsView()}.tabItem{Label("통계",systemImage:"chart.bar.xaxis")}
            NavigationStack{SettingsView()}.tabItem{Label("설정",systemImage:"gearshape")}
        }.tint(Color(red:0.08,green:0.55,blue:0.43))
    }
}
struct MonthSelector:View {
    @EnvironmentObject var ledger:Ledger
    var body:some View {
        HStack {
            Button {ledger.changeMonth(-1)}label:{Image(systemName:"chevron.left").padding(8)}
            Spacer()
            Text(ledger.month.replacingOccurrences(of:"-",with:"년 ")+"월").font(.headline).monospacedDigit()
            Spacer()
            Button {ledger.changeMonth(1)}label:{Image(systemName:"chevron.right").padding(8)}
        }.disabled(ledger.loading)
    }
}
struct SyncStatus:View {
    @EnvironmentObject var ledger:Ledger
    var body:some View {
        HStack {
            if ledger.loading {ProgressView()}
            Image(systemName:ledger.cached ? "wifi.slash" : "arrow.triangle.2.circlepath").font(.caption)
            Text(ledger.cached ? "오프라인 저장본 · "+ledger.status : ledger.status).font(.caption)
            Spacer()
            Button("새로고침"){Task{await ledger.refresh()}}.font(.caption).disabled(ledger.loading)
        }.foregroundStyle(.secondary)
    }
}
struct HomeView:View {
    @EnvironmentObject var ledger:Ledger
    @State private var showBudget=false
    @State private var budgetText=""
    @State private var error=""
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                MonthSelector()
                if let s=ledger.data?.summary {
                    VStack(alignment:.leading,spacing:14) {
                        Text(ledger.month == koreanMonth() ? "이번 달 순지출" : "선택 월 순지출").font(.subheadline).foregroundStyle(.white.opacity(0.72))
                        Text(won(s.total)).font(.system(size:38,weight:.bold,design:.rounded)).monospacedDigit().minimumScaleFactor(0.55).lineLimit(1)
                        HStack {
                            metric("오늘 지출",won(s.today))
                            Spacer()
                            metric("남은 예산",won(s.remaining))
                        }
                        ProgressView(value:s.budget > 0 ? max(0,min(1,Double(s.total)/Double(s.budget))) : 0).tint(.mint)
                        HStack {
                            Text("월 예산 "+won(s.budget)).font(.caption)
                            Spacer()
                            Button("변경"){budgetText=String(s.budget);showBudget=true}.font(.caption.weight(.semibold)).foregroundStyle(.mint)
                        }
                    }.foregroundStyle(.white).padding(22).frame(maxWidth:.infinity,alignment:.leading).background(Color(red:0.07,green:0.18,blue:0.16),in:RoundedRectangle(cornerRadius:24))
                    Text("일별 지출").font(.headline)
                    if s.daily.isEmpty {Text("아직 거래가 없습니다.").foregroundStyle(.secondary)}
                    else {
                        Chart(s.daily){b in
                            BarMark(x:.value("일",String(b.name.suffix(2))),y:.value("금액",b.total)).foregroundStyle(b.total<0 ? Color.orange:Color.teal).cornerRadius(3)
                        }.frame(height:155).chartXAxis{AxisMarks(values:.automatic(desiredCount:6))}
                    }
                    Text("카드별 지출").font(.headline)
                    if s.cards.isEmpty{Text("카드 결제 내역이 없습니다.").foregroundStyle(.secondary)}
                    ForEach(s.cards){b in
                        HStack(spacing:12){
                            Image(systemName:"creditcard").font(.title2).foregroundStyle(.teal).frame(width:45,height:45).background(.teal.opacity(0.1),in:RoundedRectangle(cornerRadius:13))
                            Text(b.name).font(.subheadline.weight(.medium))
                            Spacer()
                            Text(won(b.total)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }
                    Text("최근 거래").font(.headline)
                    ForEach(Array((ledger.data?.transactions ?? []).prefix(5))){t in TransactionRow(t:t)}
                    if s.reviewCount > 0 {Label("확인이 필요한 알림 \(s.reviewCount)건",systemImage:"exclamationmark.circle").font(.subheadline).foregroundStyle(.orange)}
                } else {ContentUnavailableView("결제 내역 없음",systemImage:"wallet.bifold",description:Text("설정에서 가계부 서버에 연결하세요."))}
                SyncStatus()
            }.padding(20)
        }.navigationTitle("Wane Finance").refreshable{await ledger.refresh()}
         .alert("월 예산 변경",isPresented:$showBudget){
             TextField("금액 (원)",text:$budgetText).keyboardType(.numberPad)
             Button("취소",role:.cancel){}
             Button("저장"){Task{do{guard let value=Int(budgetText),value>=0 else{return};try await ledger.api.budget(month:ledger.month,amount:value);await ledger.refresh()}catch{self.error=error.localizedDescription}}}
         }
         .alert("저장 실패",isPresented:Binding(get:{!error.isEmpty},set:{if !$0{error=""}})){Button("확인",role:.cancel){error=""}}message:{Text(error)}
    }
    func metric(_ label:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:4){Text(label).font(.caption).foregroundStyle(.white.opacity(0.7));Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)}
    }
}
struct TransactionRow:View {
    let t:Transaction
    var body:some View {
        HStack(spacing:12){
            Image(systemName:t.refund ? "arrow.uturn.backward":"creditcard").foregroundStyle(t.refund ? .orange:.teal).frame(width:37,height:37).background(Color.secondary.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
            VStack(alignment:.leading,spacing:3){Text(t.merchant).font(.subheadline.weight(.medium));Text(t.card+" · "+String(t.occurredAt.prefix(10))+" · "+t.category).font(.caption2).foregroundStyle(.secondary)}
            Spacer()
            Text((t.refund ? "+":"−")+won(t.amount)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(t.refund ? Color.teal:Color.primary).lineLimit(1).minimumScaleFactor(0.7)
        }.padding(.vertical,4)
    }
}
struct EditTarget:Identifiable {
    var id:String
    var entryId:String?
    var card:String, merchant:String, amount:String, kind:String, category:String
    var date:Date
    init(transaction:Transaction?=nil,review:Review?=nil) {
        id=UUID().uuidString
        entryId=transaction?.eventId ?? review?.eventId
        card=transaction?.card ?? review?.app ?? "롯데카드"
        merchant=transaction?.merchant ?? ""
        amount=transaction.map{String($0.amount)} ?? ""
        kind=transaction?.kind ?? "approval"
        category=transaction?.category ?? "기타"
        let f=ISO8601DateFormatter()
        let value=transaction?.occurredAt ?? review?.occurredAt ?? ""
        if let d=f.date(from:value){date=d}else{f.formatOptions=[.withInternetDateTime,.withFractionalSeconds];date=f.date(from:value) ?? Date()}
    }
}
struct TransactionsView:View {
    @EnvironmentObject var ledger:Ledger
    @State var editor:EditTarget?
    @State var error=""
    var body:some View {
        List {
            MonthSelector()
            SyncStatus()
            Section("결제 내역"){
                if (ledger.data?.transactions ?? []).isEmpty{Text("기록이 없습니다.").foregroundStyle(.secondary)}
                ForEach(ledger.data?.transactions ?? []){t in
                    Button{editor=EditTarget(transaction:t)}label:{TransactionRow(t:t)}.buttonStyle(.plain)
                }
            }
            Section("검토 필요"){
                if (ledger.data?.review ?? []).isEmpty{Text("검토할 알림이 없거나 오프라인 상태입니다.").font(.caption).foregroundStyle(.secondary)}
                ForEach(ledger.data?.review ?? []){r in
                    VStack(alignment:.leading,spacing:8){
                        Text(r.app).font(.headline)
                        Text(r.reason).font(.caption).foregroundStyle(.orange)
                        Text(r.raw).font(.caption2).textSelection(.enabled)
                        HStack{Button("등록"){editor=EditTarget(review:r)};Spacer();Button("제외",role:.destructive){Task{do{try await ledger.api.ignore(id:r.id);await ledger.refresh()}catch{self.error=error.localizedDescription}}}}
                        .buttonStyle(.borderless)
                    }
                }
            }
        }.navigationTitle("거래").toolbar{ToolbarItem(placement:.topBarTrailing){Button{editor=EditTarget()}label:{Image(systemName:"plus.circle.fill")}.disabled(!ledger.configured)}}
        .sheet(item:$editor){value in NavigationStack{EntryEditor(target:value)}}
        .alert("요청 실패",isPresented:Binding(get:{!error.isEmpty},set:{if !$0{error=""}})){Button("확인",role:.cancel){error=""}}message:{Text(error)}.refreshable{await ledger.refresh()}
    }
}
struct EntryEditor:View {
    @EnvironmentObject var ledger:Ledger
    @Environment(\.dismiss) var dismiss
    @State var target:EditTarget
    @State var error=""
    @State var busy=false
    var body:some View {
        Form {
            TextField("카드사",text:$target.card)
            TextField("가맹점",text:$target.merchant)
            TextField("금액 (원)",text:$target.amount).keyboardType(.numberPad)
            Picker("구분",selection:$target.kind){Text("결제").tag("approval");Text("취소·환불").tag("refund")}
            DatePicker("거래 시간",selection:$target.date)
            TextField("카테고리",text:$target.category)
            if !error.isEmpty{Text(error).foregroundStyle(.red)}
            if let id=target.entryId{Button("집계에서 제외",role:.destructive){Task{busy=true;defer{busy=false};do{try await ledger.api.ignore(id:id);await ledger.refresh();dismiss()}catch{self.error=error.localizedDescription}}}.disabled(busy)}
        }.navigationTitle(target.entryId == nil ? "거래 등록":"거래 수정")
          .toolbar{ToolbarItem(placement:.cancellationAction){Button("닫기"){dismiss()}};ToolbarItem(placement:.confirmationAction){Button("저장"){Task{await save()}}.disabled(busy || target.card.isEmpty || target.merchant.isEmpty || (Int(target.amount) ?? 0)<=0)}}
    }
    func save() async {
        guard let amount=Int(target.amount),amount>0 else{return}
        busy=true;defer{busy=false}
        let entry=EntryInput(card:target.card,merchant:target.merchant,amount:amount,kind:target.kind,occurredAt:ISO8601DateFormatter().string(from:target.date),category:target.category,eventId:target.entryId == nil ? target.id:nil)
        do{try await ledger.api.save(entry:entry,id:target.entryId);await ledger.refresh();dismiss()}catch{self.error=error.localizedDescription}
    }
}
struct StatsView:View {
    @EnvironmentObject var ledger:Ledger
    var body:some View {
        List {
            MonthSelector()
            if let s=ledger.data?.summary{
                Section("카드별 사용 금액"){ForEach(s.cards){b in bucket(b,total:s.total)}}
                Section("카테고리별 사용 금액"){ForEach(s.categories){b in bucket(b,total:s.total)}}
                Section("일별 지출"){ForEach(s.daily){b in HStack{Text(b.name);Spacer();Text(won(b.total)).monospacedDigit()}}}
            }
            SyncStatus()
        }.navigationTitle("통계").refreshable{await ledger.refresh()}
    }
    func bucket(_ b:Bucket,total:Int)->some View{
        VStack(alignment:.leading,spacing:7){HStack{Text(b.name);Spacer();Text(won(b.total)).monospacedDigit()};ProgressView(value:total>0 ? max(0,min(1,Double(b.total)/Double(total))):0).tint(.teal)}.padding(.vertical,3)
    }
}
struct SettingsView:View {
    @EnvironmentObject var ledger:Ledger
    @State private var base=""
    @State private var token=""
    @State private var message=""
    var body:some View {
        Form {
            Section("가계부 서버"){
                TextField("https://finance.example.com",text:$base).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("ADMIN_TOKEN",text:$token).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("저장 및 연결"){Task{do{try ledger.configure(base:base,token:token);await ledger.refresh();message=ledger.status}catch{message=error.localizedDescription}}}
                if !message.isEmpty{Text(message).font(.caption).foregroundStyle(.secondary)}
            }
            Section("실시간 현황"){
                Button("테스트 표시 (5분)"){Task{do{try await SpendActivity.show(amount:12500,total:486300,budget:1200000,merchant:"테스트 결제",card:"예시 카드",refund:false);message="테스트 표시 시작 (실제 거래는 등록되지 않음)"}catch{message=error.localizedDescription}}}
                Button("실시간 현황 종료"){Task{await SpendActivity.stop()}}
                Text("잠금 화면에 결제 금액이 표시됩니다. 무료 서명에서는 5분 경과 후 자동 제거가 보장되지 않습니다.").font(.caption).foregroundStyle(.secondary)
            }
            Section("데이터"){
                Button("로컬 저장본 삭제",role:.destructive){ledger.deleteCache();message="로컬 저장본만 삭제했습니다."}
                if let url=URL(string:ledger.base),url.scheme=="https"{Link("웹 가계부 열기",destination:url)}
                Text("서버가 원본이며 앱 재설치 후 다시 연결할 수 있습니다.").font(.caption).foregroundStyle(.secondary)
            }
            Section("앱 정보"){LabeledContent("버전",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.1.0")}
        }.navigationTitle("설정").onAppear{base=ledger.base;token=Secrets.read()}
    }
}

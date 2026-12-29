import SwiftUI

struct ImportPanel: View {
  @ObservedObject var m: Model
  let item: Pending
  let replaceFile: () -> Void
  @State private var name = ""
  @State private var dnsChoice: DNSChoice = .file
  var body: some View {
    let splitDNS = item.plan.needsDNSChoice
    VStack(alignment: .leading, spacing: splitDNS ? 15 : 18) {
      HStack {
        Glyph("chevron.left", "유형 다시 선택") { m.addition = .choose }
        Text("WireGuard 프로필 추가").font(.ui(size: 19, weight: .semibold))
        Spacer()
        Glyph("xmark", "닫기") { m.addition = nil }
      }
      Text(
        splitDNS
          ? "원본을 키체인에 저장해요. VPN 서버는 터널 경로에서 자동으로 제외돼요."
          : "WireGuard 설정을 확인한 뒤 프로필을 이 Mac의 키체인에 저장하세요."
      ).foregroundStyle(.secondary)
      HStack(spacing: 14) {
        RowIcon(system: "doc.text")
        VStack(alignment: .leading, spacing: 4) {
          Text(item.file).fontWeight(.semibold).lineLimit(1)
          Text("WireGuard  ·  피어 1개").foregroundStyle(.secondary).font(.ui(size: 12))
        }
        Spacer()
        Button("파일 변경", action: replaceFile).buttonStyle(.link)
      }.padding(17).panel(16)
      VStack(alignment: .leading, spacing: 9) {
        Text("프로필 이름").fontWeight(.semibold)
        TextField("프로필 이름", text: $name).textFieldStyle(.plain).padding(13).panel(
          12, selected: true)
        if !m.canSave(name) {
          Text("중복되지 않는 이름을 1~50자로 입력하세요.").font(.caption).foregroundStyle(.secondary)
        }
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Detail("VPN 서버", value: item.plan.endpoint)
          Detail("VPN 주소", value: item.plan.addresses.joined(separator: ", "))
          Detail("허용 IP", value: item.plan.allowed.joined(separator: ", "))
          Detail(
            splitDNS ? "파일 DNS" : "DNS",
            value: item.plan.dns.isEmpty ? "시스템 기본값" : item.plan.dns.joined(separator: ", "))
        }.textSelection(.enabled)
      }.frame(height: splitDNS ? 136 : 122)
      if splitDNS {
        DNSSelection(plan: item.plan, choice: $dnsChoice)
      } else {
        VStack(alignment: .leading, spacing: 8) {
          Label("VPN 서버 자동 제외", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            .fontWeight(.semibold)
          Text("서버 자체는 현재 네트워크로 직접 연결해요.").foregroundStyle(.secondary)
        }.font(.ui(size: 13)).padding(16).frame(maxWidth: .infinity, alignment: .leading)
          .background(Color.passage.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
      }
      if item.plan.overlaps_mesh {
        Label(
          "Tailscale과 경로가 겹쳐요. 동시 연결 시 기존 연결에 영향을 줄 수 있어요.", systemImage: "exclamationmark.triangle"
        )
        .font(.ui(size: 13)).foregroundStyle(Color.overlap)
      }
      Divider()
      HStack {
        Spacer()
        Button("취소") { m.addition = nil }.keyboardShortcut(.cancelAction)
        Button("프로필 저장") { m.save(name, dnsChoice: splitDNS ? dnsChoice : nil) }.keyboardShortcut(
          .defaultAction
        ).disabled(
          !m.canSave(name))
      }.controlSize(.large)
    }.font(.ui(size: 14)).padding(30).frame(width: 578).background { Wash() }
      .onAppear { name = String((item.file as NSString).deletingPathExtension.prefix(50)) }
  }
}

struct DNSSelection: View {
  let plan: Plan
  @Binding var choice: DNSChoice
  var locked = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label {
          Text("허용 IP 밖의 DNS").fontWeight(.semibold)
        } icon: {
          Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.overlap)
        }
        Spacer()
        Picker("연결 중 DNS", selection: $choice) {
          Text("파일 DNS 사용").tag(DNSChoice.file)
          Text("Mac DNS 유지").tag(DNSChoice.system)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 238).disabled(locked)
      }
      Text(plan.dnsNotice(choice)).foregroundStyle(.secondary).fixedSize(
        horizontal: false, vertical: true
      )
      .help(plan.outsideDNS?.joined(separator: ", ") ?? "")
      if locked {
        Text("연결을 해제하면 DNS 설정을 바꿀 수 있어요.").foregroundStyle(.secondary)
      }
    }
    .font(.ui(size: 13)).padding(16).panel(14)
  }
}

extension Plan {
  func dnsNotice(_ choice: DNSChoice) -> String {
    if choice == .system { return "파일에 적힌 DNS 서버는 사용하지 않고 Mac의 DNS 설정을 유지해요." }
    guard let outsideDNS, let first = outsideDNS.first else {
      return dns.isEmpty ? "" : "연결 중 프로필의 DNS 서버가 기본으로 설정돼요."
    }
    let servers = outsideDNS.count == 1 ? first : "\(first) 등 \(outsideDNS.count)개 서버"
    return "\(servers)로 보내는 DNS 요청은 이 VPN을 거치지 않을 수 있어요."
  }
}

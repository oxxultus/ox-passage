import Charts
import SwiftUI

struct ProfileScreen: View {
  @ObservedObject var m: Model
  let p: Profile
  @State private var rename = false
  @State private var name = ""
  @State private var deleting = false
  @State private var confirm = false
  @State private var draft: ConfigurationDraft?
  private var mine: Bool { m.activeID == p.id }
  private var online: Bool { mine && m.link == .online }
  private var stats: Snapshot? { online ? m.traffic : nil }
  var body: some View {
    VStack(alignment: .leading, spacing: 26) {
      VStack(alignment: .leading, spacing: 9) {
        HStack {
          VStack(alignment: .leading, spacing: 13) {
            ProfileTitle(m: m, id: .wireGuard(p.id), name: p.name)
            HStack(spacing: 12) {
              Status(title: mine ? m.link.rawValue : Link.idle.rawValue, on: online)
              if online, let since = m.since {
                Text("·")
                Text(since, style: .timer).monospacedDigit().fixedSize()
              }
              Text("·   WireGuard")
            }.font(.ui(size: 13)).foregroundStyle(.secondary)
          }
          Spacer()
          if mine {
            if [.online, .starting, .retrying].contains(m.link) {
              Action("연결 해제", "power") { m.disconnect() }
            } else {
              ProgressView().controlSize(.small)
            }
          } else {
            Action("연결", "power") {
              if p.plan.overlaps_mesh || !p.plan.dns.isEmpty {
                confirm = true
              } else {
                Task { await m.connect(p) }
              }
            }.disabled(m.link != .idle || !m.vpnReady)
          }
          Menu {
            Button("설정 편집…") {
              do { draft = try m.editConfig(p) }
              catch { m.error = (error as? Notice)?.text ?? "설정을 읽을 수 없어요." }
            }.disabled(mine)
            Button("이름 변경…") {
              name = p.name
              rename = true
            }
            Button(p.starred ? "즐겨찾기 해제" : "즐겨찾기에 추가") { m.change(p) }
            Divider()
            Button("프로필 삭제…", role: .destructive) { deleting = true }.disabled(mine)
          } label: {
            Image(systemName: "ellipsis").font(.title3).frame(width: 31, height: 30)
          }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("프로필 관리")
        }
        if mine && m.link == .permission {
          HStack {
            Text("네트워크 확장 프로그램에서 Passage를 켜면 연결이 이어져요.").foregroundStyle(.secondary)
            Button("시스템 설정 열기") { ExtensionSetup.openSettings() }.buttonStyle(.link)
          }
        } else if !m.vpnReady {
          Text("VPN 프로파일이 포함된 배포 빌드가 필요해요.").foregroundStyle(.secondary)
        } else if let other = m.connected, !mine {
          Button("먼저 \(other.name) 연결을 해제하세요.  →") { m.select(other) }.buttonStyle(.link)
        }
        HStack(spacing: 28) {
          ForEach(Pane.allCases, id: \.self) { tab in
            Button {
              m.pane = tab
            } label: {
              Text(tab.rawValue).font(
                .ui(size: 13, weight: m.pane == tab ? .semibold : .medium)
              )
              .frame(height: 42).foregroundStyle(m.pane == tab ? Color.passage : Color.secondary)
              .overlay(alignment: .bottom) {
                if m.pane == tab { Capsule().fill(Color.passage).frame(height: 2.5) }
              }
            }.buttonStyle(.plain)
          }
          Spacer()
        }.background(alignment: .bottom) { Divider() }
      }
      switch m.pane {
      case .overview: overview
      case .routes: routes
      case .history: History(entries: m.entries.filter { $0.profile == .wireGuard(p.id) })
      }
    }
    .sheet(item: $draft) { ConfigurationEditor(m: m, draft: $0) }
    .alert("프로필 이름 변경", isPresented: $rename) {
      TextField("프로필 이름", text: $name)
      Button("취소", role: .cancel) {}
      Button("저장") { m.change(p, name: name) }.disabled(!m.canSave(name, except: p.id))
    }
    .confirmationDialog(
      "‘\(p.name)’ 프로필을 삭제할까요?", isPresented: $deleting, titleVisibility: .visible
    ) {
      Button("키체인에서 삭제", role: .destructive) { m.remove(p) }
      Button("취소", role: .cancel) {}
    } message: {
      Text("이 Mac에 저장된 프로필과 개인 키가 지워져요. 원본 파일은 유지돼요.")
    }
    .confirmationDialog("VPN 경로를 적용할까요?", isPresented: $confirm, titleVisibility: .visible) {
      Button("연결") { Task { await m.connect(p) } }
      Button("취소", role: .cancel) {}
    } message: {
      Text(
        (p.plan.overlaps_mesh ? "허용 IP가 Tailscale 주소 대역과 겹쳐요. 기존 원격 연결에 영향을 줄 수 있어요. " : "")
          + p.plan.dnsNotice(p.dnsChoice ?? .file))
    }
  }

  private var overview: some View {
    VStack(spacing: 28) {
      HStack(spacing: 0) {
        node("laptopcomputer", "이 Mac", "로컬 네트워크")
        line
        node(
          online ? "checkmark.shield" : "shield", "WireGuard", p.plan.addresses.first ?? "—",
          focus: true)
        line
        node("server.rack", "VPN 서버", p.plan.host)
      }.padding(.horizontal, 24).frame(height: 146).panel(21)
      Traffic(rates: online ? m.rates : [], online: online)
      VStack(spacing: 17) {
        HStack(spacing: 22) {
          fact(
            "waveform.path.ecg", "핸드셰이크 응답",
            stats.flatMap { $0.rtt >= 0 ? "\($0.rtt) ms" : nil } ?? "—")
          Divider().frame(height: 45)
          fact("clock", "마지막 핸드셰이크", stats.flatMap { $0.age >= 0 ? "\($0.age)초 전" : nil } ?? "—")
          Divider().frame(height: 45)
          fact("point.topleft.down.to.point.bottomright.curvepath", "라우팅 방식", p.plan.routing)
        }
        Divider()
        HStack {
          Label("VPN 서버에는 현재 네트워크로 직접 연결해요.", systemImage: "checkmark.circle")
            .foregroundStyle(.secondary)
          Spacer()
          Button("경로 보기  ›") { m.pane = .routes }.buttonStyle(.link).fontWeight(.semibold)
        }.font(.ui(size: 13))
      }.padding(.horizontal, 24).padding(.vertical, 20).panel()
    }
  }
  private var line: some View {
    Rectangle().fill(online ? Color.passage.opacity(0.38) : .secondary.opacity(0.2)).frame(
      height: 2
    )
    .overlay {
      if online {
        Circle().fill(Color.passage).frame(width: 7, height: 7).padding(5).background(
          Color.passage.opacity(0.1), in: Circle())
      }
    }
    .padding(.horizontal, -55).offset(y: -25)
  }
  func node(_ icon: String, _ text: String, _ value: String, focus: Bool = false) -> some View {
    VStack(spacing: 6) {
      Image(systemName: icon).font(.system(size: 23, weight: .medium)).foregroundStyle(
        focus ? Color.white : Color.primary
      )
      .frame(width: 52, height: 52)
      .background(
        focus ? Color(rgb: 0x3368ee).gradient : Color(nsColor: .windowBackgroundColor).gradient,
        in: Circle()
      )
      .shadow(color: Color.passage.opacity(0.13), radius: 5, y: 3).padding(.bottom, 5)
      Text(text).fontWeight(.semibold)
      Text(value).font(.ui(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(
        .middle
      ).help(value)
    }.frame(width: 174)
  }
  func fact(_ icon: String, _ key: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Label(key, systemImage: icon).font(.ui(size: 12)).foregroundStyle(.secondary)
      Text(value).heading().monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private var routes: some View {
    VStack(alignment: .leading, spacing: 21) {
      HStack(spacing: 19) {
        RowIcon(system: "point.topleft.down.to.point.bottomright.curvepath")
        VStack(alignment: .leading, spacing: 7) {
          Text(p.plan.routing).heading()
          Text("허용 IP에 속하는 트래픽만 WireGuard로 보내요.").foregroundStyle(.secondary)
        }
        Spacer()
      }.padding(23).panel()
      Text("연결 경로").heading()
      VStack(spacing: 0) {
        route(stats?.remote ?? p.plan.host, "VPN 서버 자동 제외", "직접 연결")
        ForEach(p.plan.allowed, id: \.self) { ip in
          Divider()
          route(ip, "허용 IP", "WireGuard")
        }
      }.padding(.horizontal, 23).panel()
      if p.plan.overlaps_mesh {
        Label(
          "Tailscale 주소 대역과 일부 경로가 겹쳐요. 동시 연결 시 우선순위를 확인하세요.",
          systemImage: "exclamationmark.triangle")
      }
      Text("네트워크 설정").heading()
      if p.plan.needsDNSChoice {
        DNSSelection(
          plan: p.plan,
          choice: Binding(get: { p.dnsChoice ?? .file }, set: { m.change(p, dnsChoice: $0) }),
          locked: mine)
      }
      VStack(spacing: 14) {
        Detail("VPN 서버", value: p.plan.endpoint)
        Detail("VPN 주소", value: p.plan.addresses.joined(separator: ", "))
        Detail(
          p.plan.needsDNSChoice ? "파일 DNS" : "DNS",
          value: p.plan.dns.isEmpty ? "시스템 기본값" : p.plan.dns.joined(separator: ", "))
        Detail("MTU", value: "\(p.plan.mtu)")
        Detail("연결 유지", value: p.plan.keepalive.map { "\($0)초" } ?? "꺼짐")
      }.textSelection(.enabled).padding(24).panel()
    }
  }
  func route(_ address: String, _ type: String, _ destination: String) -> some View {
    HStack {
      Text(address).monospacedDigit().textSelection(.enabled).frame(
        maxWidth: .infinity, alignment: .leading)
      Text(type).foregroundStyle(.secondary).frame(width: 154, alignment: .leading)
      Text(destination).frame(width: 115, alignment: .trailing)
    }.frame(minHeight: 54)
  }
}

struct Traffic: View {
  let rates: [Rate]
  let online: Bool
  @State private var seconds = 60
  var body: some View {
    let end = rates.last?.time ?? Date()
    let start = end.addingTimeInterval(-Double(seconds))
    let values = rates.filter { $0.time >= start }
    return VStack(spacing: 17) {
      HStack(spacing: 18) {
        Text("실시간 트래픽").heading()
        Spacer()
        if let current = values.last, online {
          Label(String(format: "%.2f Mbps", current.down), systemImage: "arrow.down")
            .foregroundStyle(Color.passage)
          Label(String(format: "%.2f Mbps", current.up), systemImage: "arrow.up").foregroundStyle(
            .teal)
        }
        Picker("기간", selection: $seconds) {
          Text("최근 1분").tag(60)
          Text("최근 5분").tag(300)
        }.labelsHidden().frame(width: 106)
      }.font(.ui(size: 13, weight: .semibold)).monospacedDigit()
      if online && !values.isEmpty {
        Chart(values) { rate in
          LineMark(
            x: .value("시각", rate.time), y: .value("Mbps", rate.down), series: .value("방향", "다운로드")
          )
          .foregroundStyle(Color.passage).interpolationMethod(.monotone)
          LineMark(
            x: .value("시각", rate.time), y: .value("Mbps", rate.up), series: .value("방향", "업로드")
          )
          .foregroundStyle(.teal).interpolationMethod(.monotone)
        }.chartXScale(domain: start...end).chartXAxis {
          AxisMarks(values: .stride(by: .second, count: seconds / 4)) { _ in
            AxisValueLabel(format: .dateTime.minute().second())
          }
        }.frame(height: 138)
      } else {
        VStack(spacing: 14) {
          Image(systemName: "chart.xyaxis.line").font(.title)
          Text(online ? "통신량을 측정하고 있어요." : "연결하면 전송 속도가 표시돼요.")
        }.foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 138)
      }
    }
  }
}

struct UsageScreen: View {
  @ObservedObject var m: Model
  var body: some View {
    VStack(alignment: .leading, spacing: 28) {
      Text("사용량").font(.pageTitle)
      Text(m.connected.map { "\($0.name)  ·  현재 WireGuard 세션" } ?? "활성 WireGuard 세션이 없어요.")
        .foregroundStyle(.secondary)
      HStack(spacing: 24) {
        Detail("다운로드", value: bytes(m.traffic?.received))
        Divider().frame(height: 35)
        Detail("업로드", value: bytes(m.traffic?.sent))
      }.padding(23).panel()
      Traffic(rates: m.rates, online: m.link == .online)
    }
  }
  func bytes(_ count: UInt64?) -> String {
    count.map { ByteCountFormatter.string(fromByteCount: Int64(clamping: $0), countStyle: .file) }
      ?? "—"
  }
}

struct History: View {
  let entries: [Entry]
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("이번 실행 기록").heading()
      if entries.isEmpty {
        Text("아직 기록이 없어요.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 186)
          .panel()
      } else {
        LazyVStack(spacing: 0) {
          ForEach(entries) { e in
            if e.id != entries.first?.id { Divider().padding(.leading, 60) }
            HStack(spacing: 18) {
              RowIcon(system: e.symbol)
              VStack(alignment: .leading, spacing: 6) {
                Text(e.title).fontWeight(.semibold)
                Text(e.detail).font(.ui(size: 13)).foregroundStyle(.secondary)
              }
              Spacer()
              Text(e.time, style: .time).font(.ui(size: 12)).foregroundStyle(.secondary)
            }.frame(height: 82)
          }
        }.padding(.horizontal, 24).padding(.vertical, 6).panel()
      }
    }
  }
}

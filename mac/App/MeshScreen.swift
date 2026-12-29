import SwiftUI

struct MeshScreen: View {
  @ObservedObject var m: Model
  @State private var query = ""
  @State private var confirm = false
  @State private var targetState = false
  @State private var copied: String?
  @AppStorage("hideOffline") private var onlineOnly = false

  var body: some View {
    VStack(alignment: .leading, spacing: 28) {
      HStack {
        VStack(alignment: .leading, spacing: 13) {
          ProfileTitle(m: m, id: .tailscale, name: "Tailscale")
          HStack(spacing: 12) {
            Status(title: m.meshStatus, on: m.meshOn)
            if let net = m.mesh.value {
              Text("·   \(net.name)").font(.ui(size: 13)).foregroundStyle(.secondary).lineLimit(
                1)
            }
          }
        }
        Spacer()
        if m.meshBusy {
          ProgressView().controlSize(.small)
        } else if let net = m.mesh.value, [.running, .stopped].contains(net.state) {
          Action(m.meshOn ? "연결 해제" : "연결", "power") {
            if m.meshOn || m.connected?.plan.overlaps_mesh == true {
              targetState = !m.meshOn
              confirm = true
            } else {
              Task { await m.setMesh(true) }
            }
          }.disabled(m.refreshing)
        }
      }
      switch m.mesh {
      case .loading:
        LoadingSkeleton(.devices)
      case .failure(let reason, let missing):
        VStack(spacing: 20) {
          MeshMark().frame(width: 44, height: 44)
          Text(reason).heading().multilineTextAlignment(.center)
          HStack {
            if missing {
              SwiftUI.Link(
                "Tailscale 다운로드", destination: URL(string: "https://tailscale.com/download/mac")!)
            } else {
              Button("Tailscale 열기") { Task { await m.openMesh() } }
            }
            Button("다시 시도") { Task { await m.refreshMesh() } }.disabled(m.refreshing)
          }
        }.padding(30).frame(maxWidth: .infinity, minHeight: 310).panel()
      case .loaded(let net):
        HStack(spacing: 21) {
          Image(systemName: "laptopcomputer").font(.system(size: 28)).foregroundStyle(.white).frame(
            width: 58, height: 58
          )
          .background(
            LinearGradient(
              colors: [Color(rgb: 0x548fff), Color(rgb: 0x1f55d9)], startPoint: .top,
              endPoint: .bottom), in: RoundedRectangle(cornerRadius: 19))
          VStack(alignment: .leading, spacing: 8) {
            Text(net.local?.name ?? "이 Mac").font(.ui(size: 16, weight: .semibold)).lineLimit(1)
            Text(m.meshOn ? "이 Mac    ·    \(net.local?.ip ?? "주소 확인 중")" : "연결을 시작하면 주소가 표시돼요.")
              .font(.ui(size: 13)).foregroundStyle(.secondary).textSelection(.enabled)
          }
          Spacer()
          Button {
            Task { await m.openMesh() }
          } label: {
            HStack {
              Text("Tailscale 열기")
              Image(systemName: "arrow.up.right")
            }
          }.buttonStyle(.link).font(.ui(size: 13, weight: .semibold))
        }.padding(.horizontal, 24).frame(height: 112).panel()
        if net.warnings > 0 {
          Label(
            "Tailscale에 확인이 필요한 알림이 \(net.warnings)개 있어요.", systemImage: "exclamationmark.circle"
          ).foregroundStyle(.secondary)
        }
        if m.conflict {
          Label(
            "WireGuard 허용 IP와 Tailscale 주소가 겹쳐요. 연결 경로를 확인하세요.",
            systemImage: "exclamationmark.triangle")
        }
        if m.meshOn {
          devices(net)
        } else {
          Text("기기").heading()
          VStack(spacing: 16) {
            MeshMark().frame(width: 46, height: 46).foregroundStyle(.secondary)
            Text(net.state == .stopped ? "Tailscale 연결이 꺼져 있어요" : net.state.rawValue).heading()
            Text(
              net.state == .stopped
                ? "연결하면 같은 네트워크에 있는 기기를 볼 수 있어요." : "Tailscale 앱에서 연결 상태를 확인하세요."
            ).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity, minHeight: 290).panel()
        }
      }
    }
    .revealWhenLoaded(m.isReadingMesh)
    .confirmationDialog(
      !targetState ? "Tailscale 연결을 해제할까요?" : "Tailscale을 연결할까요?", isPresented: $confirm,
      titleVisibility: .visible
    ) {
      if !targetState {
        Button("연결 해제", role: .destructive) { Task { await m.setMesh(false) } }
      } else {
        Button("연결") { Task { await m.setMesh(true) } }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text(
        !targetState
          ? "Tailscale을 사용 중인 원격 접속이 끊길 수 있어요." : "현재 WireGuard 경로와 일부 Tailscale 주소가 겹칠 수 있어요.")
    }
  }
  @ViewBuilder func devices(_ net: Tailnet) -> some View {
    let peers = net.peers.filter { p in
      (!onlineOnly || p.online)
        && (query.isEmpty || p.name.localizedCaseInsensitiveContains(query) || p.ip.contains(query))
    }
    HStack(spacing: 14) {
      Text("기기").heading()
      Text("온라인 \(net.peers.filter(\.online).count) / \(net.peers.count)").foregroundStyle(
        .secondary
      ).font(.ui(size: 13))
      Spacer()
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("이름 또는 IP 검색", text: $query).textFieldStyle(.plain)
      }
      .font(.ui(size: 13)).padding(.horizontal, 13).frame(width: 216, height: 35).panel(12)
    }.padding(.bottom, -10)
    if peers.isEmpty {
      Text(net.peers.isEmpty ? "표시할 다른 기기가 없어요." : "필터와 일치하는 기기가 없어요.")
        .frame(maxWidth: .infinity, minHeight: 140).panel().foregroundStyle(.secondary)
    } else {
      LazyVStack(spacing: 0) {
        ForEach(peers) { p in
          if p.id != peers.first?.id { Divider().padding(.leading, 62) }
          HStack(spacing: 18) {
            RowIcon(system: icon(p.os))
            VStack(alignment: .leading, spacing: 6) {
              Text(p.name).font(.ui(size: 14, weight: .semibold)).lineLimit(1)
              Text(p.os).foregroundStyle(.secondary).font(.ui(size: 12))
            }.frame(maxWidth: .infinity, alignment: .leading)
            Status(title: p.online ? "온라인" : "오프라인", on: p.online).frame(
              width: 96, alignment: .leading)
            Text(p.ip).monospacedDigit().foregroundStyle(.secondary).textSelection(.enabled)
              .lineLimit(1).truncationMode(.middle)
              .frame(maxWidth: 219, alignment: .trailing)
            Glyph(copied == p.ip ? "checkmark" : "doc.on.doc", "IP 복사") {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(p.ip, forType: .string)
              copied = p.ip
              Task {
                try? await Task.sleep(for: .seconds(1.5))
                if copied == p.ip { copied = nil }
              }
            }.foregroundStyle(copied == p.ip ? Color.online : .secondary)
          }.frame(height: 82)
        }
      }.padding(.horizontal, 24).padding(.vertical, 7).panel()
    }
  }
  func icon(_ os: String) -> String {
    switch os.lowercased() {
    case "ios", "android": return "iphone"
    case "macos", "windows": return "desktopcomputer"
    default: return "server.rack"
    }
  }
}

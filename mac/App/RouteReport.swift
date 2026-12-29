import Foundation
import Network

/// A CIDR is a prefix of an IPv4 or IPv6 address in network byte order.
struct AddressBlock: Hashable {
  let network: [UInt8]
  let prefix: Int
  let label: String
  var family: String { network.count == 4 ? "IPv4" : "IPv6" }

  init?(_ input: String) {
    let parts = input.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 2, let length = Int(parts[1]), length >= 0, !parts[0].contains("%") else {
      return nil
    }
    let host = String(parts[0])
    guard let data = IPv4Address(host)?.rawValue ?? IPv6Address(host)?.rawValue,
      length <= data.count * 8
    else { return nil }
    prefix = length
    network = data.enumerated().map { i, byte in
      byte & (0xff << min(8, max(0, 8 * i + 8 - length)))
    }
    let normalized = Data(network)
    guard
      let address = IPv4Address(normalized)?.debugDescription
        ?? IPv6Address(normalized)?.debugDescription
    else { return nil }
    label = address + "/" + String(length)
  }

  func contains(_ other: Self) -> Bool {
    guard network.count == other.network.count, prefix <= other.prefix else { return false }
    let bytes = prefix / 8
    guard network.prefix(bytes).elementsEqual(other.network.prefix(bytes)) else { return false }
    let bits = prefix % 8
    return bits == 0 || (network[bytes] ^ other.network[bytes]) >> (8 - bits) == 0
  }

  /// Fractional position of a contained block in this address space, without integer overflow on /0.
  func placement(of child: Self) -> (offset: Double, width: Double) {
    var width = 1.0
    var offset = 0.0
    for bit in prefix..<child.prefix {
      width *= 0.5
      if child.network[bit / 8] & (0x80 >> (bit % 8)) != 0 { offset += width }
    }
    return (offset, width)
  }
}

struct RouteReport {
  struct Route {
    let owner: ProfileID
    let block: AddressBlock
  }
  struct Match {
    let outer, inner: Route
  }
  let input: [ProfileID: [String]]
  let blocks: [ProfileID: [AddressBlock]]
  let matches: [Match]
  let count: Int
  var compared: Int { blocks.values.filter { !$0.isEmpty }.count }

  init(_ input: [ProfileID: [String]]) {
    self.input = input
    // CIDRs of one family are disjoint or nested. Walk containing ranges only.
    let ordered = input.flatMap { owner, strings in
      Set(strings.compactMap(AddressBlock.init)).map { Route(owner: owner, block: $0) }
    }.sorted {
      let a = $0.block
      let b = $1.block
      if a.network.count != b.network.count { return a.network.count < b.network.count }
      if a.network != b.network { return a.network.lexicographicallyPrecedes(b.network) }
      if a.prefix != b.prefix { return a.prefix < b.prefix }
      return $0.owner.sortKey < $1.owner.sortKey
    }
    var stack: [Route] = []
    var found: [Match] = []
    var groups: [ProfileID: [AddressBlock]] = [:]
    var total = 0
    for route in ordered {
      while let parent = stack.last, !parent.block.contains(route.block) { stack.removeLast() }
      if stack.contains(where: { $0.owner == route.owner }) { continue }
      groups[route.owner, default: []].append(route.block)
      total += stack.count
      for parent in stack.prefix(200 - found.count) {
        found.append(Match(outer: parent, inner: route))
      }
      stack.append(route)
    }
    blocks = groups
    matches = found
    count = total
  }
}
extension ProfileID {
  fileprivate var sortKey: String {
    if case .wireGuard(let id) = self { return id.uuidString }
    return favoriteKey ?? ""
  }
}

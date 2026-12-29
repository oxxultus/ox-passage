import NetworkExtension

extension TunnelPlan {
  private func mask(_ bits: Int) -> String {
    let value: UInt32 = bits == 0 ? 0 : UInt32.max << (32 - bits)
    return [24, 16, 8, 0].map { String((value >> $0) & 255) }.joined(separator: ".")
  }

  // Only values from the Rust validator reach this function. Avoid implicit
  // connected subnets, which could capture traffic outside AllowedIPs.
  func settings(remote: String) -> NEPacketTunnelNetworkSettings {
    let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: remote)
    settings.mtu = NSNumber(value: profile.mtu)
    let addresses = profile.addresses.map { String($0.prefix(while: { $0 != "/" })) }
    let v4 = addresses.filter { !$0.contains(":") }
    let v6 = addresses.filter { $0.contains(":") }
    let routes = profile.allowed.map { $0.split(separator: "/") }
    if !v4.isEmpty {
      let config = NEIPv4Settings(addresses: v4, subnetMasks: v4.map { _ in mask(32) })
      config.includedRoutes = routes.filter { !$0[0].contains(":") }.map {
        NEIPv4Route(destinationAddress: String($0[0]), subnetMask: mask(Int($0[1])!))
      }
      if !remote.contains(":") {
        config.excludedRoutes = [NEIPv4Route(destinationAddress: remote, subnetMask: mask(32))]
      }
      settings.ipv4Settings = config
    }
    if !v6.isEmpty {
      let config = NEIPv6Settings(addresses: v6, networkPrefixLengths: v6.map { _ in 128 })
      config.includedRoutes = routes.filter { $0[0].contains(":") }.map {
        NEIPv6Route(
          destinationAddress: String($0[0]), networkPrefixLength: NSNumber(value: Int($0[1])!))
      }
      if remote.contains(":") {
        config.excludedRoutes = [NEIPv6Route(destinationAddress: remote, networkPrefixLength: 128)]
      }
      settings.ipv6Settings = config
    }
    if !dns.isEmpty {
      let resolver = NEDNSSettings(servers: dns)
      resolver.matchDomains = [""]
      settings.dnsSettings = resolver
    }
    return settings
  }
}

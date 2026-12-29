import AppKit

func checkRanges() {
  let a = ProfileID.wireGuard(UUID())
  let b = ProfileID.l2tp("sample")
  let wide = AddressBlock("10.24.3.5/16")!
  let small = AddressBlock("10.24.64.7/18")!
  precondition(wide.label == "10.24.0.0/16" && wide.contains(small) && !small.contains(wide))
  let geometry = wide.placement(of: small)
  precondition(geometry.offset == 0.25 && geometry.width == 0.25)
  precondition(AddressBlock("::/0")!.contains(AddressBlock("ffff::/128")!))
  precondition(!AddressBlock("::/0")!.contains(small))
  precondition(AddressBlock("fe04::/129") == nil && AddressBlock("172.16.0.0/33") == nil)
  let input = [
    a: ["0.0.0.0/0", "::/0", "10.0.0.0/8"],
    b: ["10.24.64.0/18", "10.24.64.0/18", "fd7a:115c:a1e0::1/128"],
    .tailscale: ["100.64.0.0/10", "fd7a:115c:a1e0::/48"],
  ]
  let report = RouteReport(input)
  precondition(report.count == 5 && report.compared == 3)
  precondition(
    report.matches.allSatisfy {
      $0.outer.owner != $0.inner.owner && $0.outer.block.contains($0.inner.block)
    })
  precondition(RouteReport([a: ["10.0.0.0/25"], b: ["10.0.0.128/25"]]).count == 0)
  precondition(RouteReport([a: ["2001:db8::/63"], b: ["2001:db8:0:1::/64"]]).count == 1)
  precondition(RouteReport([a: ["1.1.1.1/32"], b: ["1.1.1.1/32"]]).count == 1)
  precondition(MacL2TP.explicitRoutes(["OverridePrimary": 1], v4: true) == ["0.0.0.0/0"])
  precondition(
    MacL2TP.explicitRoutes(
      [
        "AdditionalRoutes": [
          ["DestinationAddress": "10.1.2.1", "SubnetMask": "255.255.255.0"],
          ["DestinationAddress": "10.1.3.1", "SubnetMask": "255.0.255.0"],
        ]
      ], v4: true) == ["10.1.2.0/24"])
  let many = RouteReport([a: ["0.0.0.0/0"], b: (0...255).map { "192.0.2.\($0)/32" }])
  precondition(many.matches.count == 200 && many.count == 256)
  print(
    "Passed: CIDR normalization, overlaps, geometry, route sources, deduplication and display limit"
  )
}

@MainActor func checkArtwork() throws {
  let icon = Brand.artwork
  precondition(!icon.isTemplate && icon.size == NSSize(width: 20, height: 18))
  let bitmap = NSBitmapImageRep(data: icon.tiffRepresentation!)!
  var white = 0
  for x in 0..<bitmap.pixelsWide {
    for y in 0..<bitmap.pixelsHigh {
      let color = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
      if color.alphaComponent > 0.8 {
        precondition(min(color.redComponent, color.greenComponent, color.blueComponent) > 0.98)
        precondition(x > 0 && y > 0 && x < bitmap.pixelsWide - 1 && y < bitmap.pixelsHigh - 1)
        white += 1
      }
    }
  }
  precondition(white > 30)
  print("Passed: white menu bar artwork with transparent margins")
}

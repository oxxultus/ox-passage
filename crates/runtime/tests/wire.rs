use base64::{Engine, engine::general_purpose::STANDARD};
use boringtun::x25519::{PublicKey, StaticSecret};
use passage_core::{Error, parse};
use passage_runtime::*;
use std::ptr::null_mut;
fn config(a: u8, b: u8) -> String {
    let peer = PublicKey::from(&StaticSecret::from([b; 32]));
    format!(
        "[Interface]\nPrivateKey = {}\nAddress = 10.12.0.{a}/32\n[Peer]\nPublicKey={}\nEndpoint=192.0.2.{b}:51820\nAllowedIPs=10.12.0.0/24,192.0.2.0/24\nPresharedKey={}\n",
        STANDARD.encode([a; 32]),
        STANDARD.encode(peer.as_bytes()),
        STANDARD.encode([13; 32])
    )
}
#[test]
fn rejects_unsafe_or_ambiguous_profiles() {
    let base = config(1, 2);
    for (file, err) in [
        (base.clone() + "PostUp = echo 1", Error::Unsupported),
        (base.clone() + "[Peer]", Error::Unsupported),
        (base.clone() + "Endpoint = abc.org:1", Error::Duplicate),
        (
            base.replace("192.0.2.2:51820", "127.0.0.1:51820"),
            Error::Endpoint,
        ),
        (base.replace("[Peer]", "DNS=invalid\n[Peer]"), Error::Dns),
        (base.replace("[Peer]", "DNS=127.0.0.1\n[Peer]"), Error::Dns),
        (base.replace("[Peer]", "DNS=::\n[Peer]"), Error::Dns),
        (
            base.replace("[Peer]", "DNS=1.1.1.1,ff02::1\n[Peer]"),
            Error::Dns,
        ),
        (base.replace("[Peer]", "MTU=600\n[Peer]"), Error::Mtu),
        (
            base.replace("[Peer]", "[Peer]\nAllowedIPs=::/0"),
            Error::Route,
        ),
        (base.replace(&STANDARD.encode([1; 32]), "bad"), Error::Key),
        ("x".repeat(65537), Error::TooLarge),
    ] {
        assert_eq!(parse(file.as_bytes()).err(), Some(err))
    }
    assert!(!parse(base.as_bytes()).unwrap().plan.overlaps_mesh);
    let all = base.replace("10.12.0.0/24", "0.0.0.0/0");
    assert!(parse(all.as_bytes()).unwrap().plan.overlaps_mesh);
    let six = base
        .replace(
            "[Peer]",
            "Address=fd01::1/128\n[Peer]\nAllowedIPs=fd7a:115c:a1e0::2/128",
        )
        .replace("192.0.2.2:51820", "[2001:db8::1]:51820");
    assert!(parse(six.as_bytes()).unwrap().plan.overlaps_mesh);
}
#[test]
fn split_tunnel_dns_preserves_resolvers_without_expanding_allowed_ips() {
    use std::net::IpAddr;
    let base = config(1, 2);
    let text = base.replace("[Peer]", "DNS=10.12.0.5,1.1.1.1\nDNS=2001:db8::53\n[Peer]");
    let plan = parse(text.as_bytes()).unwrap().plan;
    let resolvers = ["10.12.0.5", "1.1.1.1", "2001:db8::53"].map(|s| s.parse::<IpAddr>().unwrap());
    assert_eq!(plan.dns, resolvers);
    assert_eq!(plan.outside_dns, resolvers[1..]);
    assert_eq!(plan.allowed, parse(base.as_bytes()).unwrap().plan.allowed);
    let full_v4 = text.replace("10.12.0.0/24", "0.0.0.0/0");
    assert_eq!(
        parse(full_v4.as_bytes()).unwrap().plan.outside_dns,
        [resolvers[2]]
    );
    let both = full_v4.replace(
        "[Peer]",
        "Address=fd00::1/128\n[Peer]\nAllowedIPs=2001:db8::53/128",
    );
    assert!(parse(both.as_bytes()).unwrap().plan.outside_dns.is_empty());
    let ip = "192.0.2.2";
    let t = unsafe { passage_create(text.as_ptr(), text.len(), ip.as_ptr(), ip.len()) };
    assert!(!t.is_null());
    let mut c = Client(t);
    // Even a packet addressed to an explicitly configured external DNS must not enter the tunnel.
    let packet = [
        0x45, 0, 0, 28, 0, 0, 0, 0, 64, 17, 0, 0, 10, 12, 0, 1, 1, 1, 1, 1, 4, 0, 0, 53, 0, 8, 0, 0,
    ];
    c.step(2, &packet, 0);
    let same = text.replace("1.1.1.1", ip);
    assert!(unsafe { passage_create(same.as_ptr(), same.len(), ip.as_ptr(), ip.len()) }.is_null());
}
#[test]
fn inspector_exposes_only_plan_and_checks_bounds() {
    let f = config(1, 2);
    let mut out = [0; 1024];
    unsafe {
        let n = passage_inspect(f.as_ptr(), f.len(), out.as_mut_ptr(), out.len());
        assert!(n > 0);
        let s = std::str::from_utf8(&out[..n as usize]).unwrap();
        assert!(s.contains("10.12.0.1/32"));
        for v in f
            .lines()
            .filter(|l| l.contains("Key"))
            .map(|l| l.split_once('=').unwrap().1.trim())
        {
            assert!(!s.contains(v))
        }
        assert!(passage_inspect(f.as_ptr(), f.len(), out.as_mut_ptr(), 1) < 0);
        assert!(passage_inspect(null_mut(), 1, null_mut(), 1) < 0);
        assert!(passage_create(f.as_ptr(), f.len(), b"192.0.2.3".as_ptr(), 9).is_null());
        assert!(!passage_stats(null_mut(), null_mut()));
    }
}
struct Client(*mut PassageSession);
impl Drop for Client {
    fn drop(&mut self) {
        unsafe { passage_free(self.0) }
    }
}
impl Client {
    fn new(a: u8, b: u8) -> Self {
        let f = config(a, b);
        let ip = format!("192.0.2.{b}");
        let t = unsafe { passage_create(f.as_ptr(), f.len(), ip.as_ptr(), ip.len()) };
        assert!(!t.is_null());
        Self(t)
    }
    fn step(&mut self, op: i32, data: &[u8], expected: i32) -> Vec<u8> {
        let mut buf = vec![0; 65568];
        let mut kind = -1;
        let n = unsafe {
            passage_step(
                self.0,
                op,
                data.as_ptr(),
                data.len(),
                buf.as_mut_ptr(),
                buf.len(),
                &mut kind,
            )
        };
        assert!(n >= 0);
        assert_eq!(kind, expected);
        buf.truncate(n as usize);
        buf
    }
}
#[test]
fn handshake_and_bidirectional_tunnel_with_policy() {
    let (mut a, mut b) = (Client::new(1, 2), Client::new(2, 1));
    let init = a.step(0, &[], 1);
    let reply = b.step(3, &init, 1);
    let ack = a.step(3, &reply, 1);
    b.step(3, &ack, 0);
    let mut packet = vec![
        0x45, 0, 0, 24, 0, 0, 0, 0, 64, 1, 0, 0, 10, 12, 0, 1, 10, 12, 0, 2, 1, 2, 3, 4,
    ];
    let cipher = a.step(2, &packet, 1);
    assert_ne!(cipher, packet);
    assert_eq!(b.step(3, &cipher, 2), packet);
    packet.swap(15, 19);
    let response = b.step(2, &packet, 1);
    assert_eq!(a.step(3, &response, 2), packet);
    packet.swap(15, 19);
    packet[16..20].copy_from_slice(&[192, 0, 2, 2]);
    a.step(2, &packet, 0);
    packet[16] = 8;
    a.step(2, &packet, 0);
    packet[16..20].copy_from_slice(&[10, 12, 0, 2]);
    packet[15] = 3;
    a.step(2, &packet, 0);
    a.step(2, &[0x45], 0);
}

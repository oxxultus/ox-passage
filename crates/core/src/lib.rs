//! WireGuard client policy. No system calls, storage, IPC or crypto implementation.
use base64::{Engine, engine::general_purpose::STANDARD};
use ipnet::IpNet;
use serde::Serialize;
use std::{
    collections::HashSet,
    net::{IpAddr, SocketAddr},
};
use zeroize::Zeroizing;

pub const LIMIT: usize = 65536;
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum Error {
    Invalid = 1,
    Key,
    Endpoint,
    Address,
    Route,
    Unsupported,
    Duplicate,
    Dns,
    TooLarge,
    Mtu,
}

/// The only serializable view. Never add private material or arbitrary user-supplied strings.
#[derive(Serialize, Clone)]
pub struct Plan {
    pub addresses: Vec<IpNet>,
    pub allowed: Vec<IpNet>,
    pub host: String,
    pub port: u16,
    pub dns: Vec<IpAddr>,
    // Omit when empty so profiles saved before split-DNS support still compare equal.
    #[serde(rename = "outsideDNS", skip_serializing_if = "Vec::is_empty")]
    pub outside_dns: Vec<IpAddr>,
    pub mtu: u16,
    pub keepalive: Option<u16>,
    pub overlaps_mesh: bool,
}
pub struct Keys {
    pub private: Zeroizing<[u8; 32]>,
    pub public: [u8; 32],
    pub psk: Option<Zeroizing<[u8; 32]>>,
}
pub struct Profile {
    pub plan: Plan,
    pub keys: Keys,
}

fn key(value: &str) -> Result<Zeroizing<[u8; 32]>, Error> {
    let mut bytes = Zeroizing::new([0; 32]);
    if STANDARD.decode_slice(value, &mut bytes[..]).ok() != Some(32) || *bytes == [0; 32] {
        return Err(Error::Key);
    }
    Ok(bytes)
}
fn unicast(ip: IpAddr) -> bool {
    !ip.is_unspecified()
        && !ip.is_multicast()
        && !ip.is_loopback()
        && !matches!(ip,IpAddr::V4(v) if v.is_broadcast())
}
fn endpoint(value: &str) -> Result<(String, u16), Error> {
    if let Ok(s) = value.parse::<SocketAddr>() {
        if s.port() == 0 || !unicast(s.ip()) || value.contains('%') {
            return Err(Error::Endpoint);
        }
        return Ok((s.ip().to_string(), s.port()));
    }
    let (name, p) = value.rsplit_once(':').ok_or(Error::Endpoint)?;
    let port = p.parse::<u16>().map_err(|_| Error::Endpoint)?;
    if port == 0
        || name.len() > 253
        || !name.bytes().any(|b| b.is_ascii_alphabetic())
        || name.split('.').any(|l| {
            l.is_empty()
                || l.len() > 63
                || l.starts_with('-')
                || l.ends_with('-')
                || !l.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
        })
    {
        return Err(Error::Endpoint);
    }
    Ok((name.to_ascii_lowercase(), port))
}
fn net(value: &str) -> Result<IpNet, Error> {
    value
        .parse::<IpNet>()
        .or_else(|_| value.parse::<IpAddr>().map(IpNet::from))
        .map_err(|_| Error::Address)
}
pub fn parse(input: &[u8]) -> Result<Profile, Error> {
    if input.len() > LIMIT {
        return Err(Error::TooLarge);
    }
    let raw = std::str::from_utf8(input)
        .map_err(|_| Error::Invalid)?
        .trim_start_matches('\u{feff}');
    let (mut private, mut public, mut psk, mut remote, mut keepalive) =
        (None, None, None, None, None);
    let (mut addresses, mut allowed, mut dns, mut mtu) = (vec![], vec![], vec![], 1280u16);
    let mut section = 0;
    let mut seen = HashSet::new();
    for line in raw.lines() {
        if line.len() > 8192 || line.contains('\0') {
            return Err(Error::Invalid);
        }
        let line = line.split('#').next().unwrap_or_default().trim();
        if line.is_empty() {
            continue;
        }
        if line.starts_with('[') {
            section = match (section, line) {
                (0, "[Interface]") => 1,
                (1, "[Peer]") => 2,
                (_, "[Peer]") => return Err(Error::Unsupported),
                _ => return Err(Error::Invalid),
            };
            continue;
        }
        let (k, v) = line.split_once('=').ok_or(Error::Invalid)?;
        let (k, v) = (k.trim(), v.trim());
        if v.is_empty() {
            return Err(Error::Invalid);
        }
        if !seen.insert((section, k)) && !matches!(k, "Address" | "DNS" | "AllowedIPs") {
            return Err(Error::Duplicate);
        }
        match (section, k) {
            (1, "PrivateKey") => private = Some(key(v)?),
            (2, "PublicKey") => public = Some(*key(v)?),
            (2, "PresharedKey") => psk = Some(key(v)?),
            (2, "Endpoint") => remote = Some(endpoint(v)?),
            (2, "PersistentKeepalive") => {
                keepalive = Some(v.parse::<u16>().map_err(|_| Error::Invalid)?).filter(|n| *n != 0)
            }
            (1, "MTU") => {
                mtu = v.parse().map_err(|_| Error::Mtu)?;
                if !(1280..=9000).contains(&mtu) {
                    return Err(Error::Mtu);
                }
            }
            (1, "Address") => {
                for value in v.split(',') {
                    let a = net(value.trim())?;
                    if !unicast(a.addr())
                        || addresses.len() >= 8
                        || addresses.iter().any(|n: &IpNet| n.addr() == a.addr())
                    {
                        return Err(Error::Address);
                    }
                    addresses.push(a)
                }
            }
            (1, "DNS") => {
                for value in v.split(',') {
                    let a = value.trim().parse::<IpAddr>().map_err(|_| Error::Dns)?;
                    if !unicast(a) || dns.len() >= 8 {
                        return Err(Error::Dns);
                    }
                    dns.push(a)
                }
            }
            (2, "AllowedIPs") => {
                for value in v.split(',') {
                    if allowed.len() >= 512 {
                        return Err(Error::Route);
                    }
                    allowed.push(net(value.trim()).map_err(|_| Error::Route)?.trunc())
                }
            }
            // Never execute wg-quick hooks, or silently discard fields affecting traffic.
            _ => return Err(Error::Unsupported),
        }
    }
    let (host, port) = remote.ok_or(Error::Endpoint)?;
    if addresses.is_empty() {
        return Err(Error::Address);
    }
    if allowed.is_empty()
        || allowed.iter().any(|n| {
            !addresses
                .iter()
                .any(|a| a.addr().is_ipv4() == n.addr().is_ipv4())
        })
    {
        return Err(Error::Route);
    }
    let allowed = IpNet::aggregate(&allowed);
    // A resolver is not a route. Report coverage to the client without granting
    // the peer additional destinations, even for mixed IPv4 and IPv6 lists.
    let outside_dns = dns
        .iter()
        .copied()
        .filter(|a| !allowed.iter().any(|n| n.contains(a)))
        .collect();
    Ok(Profile {
        plan: Plan {
            overlaps_mesh: ["100.64.0.0/10", "fd7a:115c:a1e0::/48"]
                .iter()
                .filter_map(|s| s.parse::<IpNet>().ok())
                .any(|mesh| {
                    allowed
                        .iter()
                        .any(|r| r.contains(&mesh) || mesh.contains(r))
                }),
            addresses,
            allowed,
            host,
            port,
            dns,
            outside_dns,
            mtu,
            keepalive,
        },
        keys: Keys {
            private: private.ok_or(Error::Key)?,
            public: public.ok_or(Error::Key)?,
            psk,
        },
    })
}

/// Output port. Only the runtime adapter knows which WireGuard library is in use.
pub trait Tunnel {
    fn send<'a>(&mut self, packet: &[u8], out: &'a mut [u8]) -> Output<'a>;
    fn receive<'a>(&mut self, peer: IpAddr, datagram: &[u8], out: &'a mut [u8]) -> Output<'a>;
    fn tick<'a>(&mut self, out: &'a mut [u8]) -> Output<'a>;
    fn handshake<'a>(&mut self, out: &'a mut [u8]) -> Output<'a>;
}
pub enum Output<'a> {
    Idle,
    Network(&'a [u8]),
    Device(&'a [u8]),
    Expired,
    Drop,
}
pub enum Event<'a> {
    Packet(&'a [u8]),
    Datagram(&'a [u8]),
    Timer,
    Connect,
}
pub struct Session<T> {
    pub tunnel: T,
    plan: Plan,
    remote: IpAddr,
}
impl<T: Tunnel> Session<T> {
    pub fn new(tunnel: T, plan: Plan, remote: IpAddr) -> Result<Self, Error> {
        if !unicast(remote)
            || plan.dns.contains(&remote)
            || plan.addresses.iter().any(|a| a.addr() == remote)
            || plan.host.parse::<IpAddr>().is_ok_and(|ip| ip != remote)
        {
            return Err(Error::Endpoint);
        }
        Ok(Self {
            tunnel,
            plan,
            remote,
        })
    }
    fn permits(&self, ip: IpAddr) -> bool {
        ip != self.remote && self.plan.allowed.iter().any(|r| r.contains(&ip))
    }
    pub fn handle<'a>(&mut self, event: Event, out: &'a mut [u8]) -> Output<'a> {
        if out.len() < 65568 {
            return Output::Drop;
        }
        let result = match event {
            Event::Connect => self.tunnel.handshake(out),
            Event::Timer => self.tunnel.tick(out),
            Event::Packet(p) => {
                let Some((source, target)) = endpoints(p) else {
                    return Output::Drop;
                };
                if p.len() > self.plan.mtu as usize
                    || !self.permits(target)
                    || !self.plan.addresses.iter().any(|a| a.addr() == source)
                {
                    return Output::Drop;
                }
                self.tunnel.send(p, out)
            }
            Event::Datagram(p) if p.len() <= 65535 => self.tunnel.receive(self.remote, p, out),
            _ => return Output::Drop,
        };
        if let Output::Device(p) = result {
            let Some((source, target)) = endpoints(p) else {
                return Output::Drop;
            };
            if !self.permits(source) || !self.plan.addresses.iter().any(|a| a.addr() == target) {
                return Output::Drop;
            }
        }
        result
    }
}
fn endpoints(p: &[u8]) -> Option<(IpAddr, IpAddr)> {
    match p.first()? >> 4 {
        4 if p.len() >= 20
            && p[0] & 15 >= 5
            && (p[0] as usize & 15) * 4 <= p.len()
            && usize::from(u16::from_be_bytes([p[2], p[3]])) == p.len() =>
        {
            Some((
                IpAddr::from(<[u8; 4]>::try_from(&p[12..16]).ok()?),
                IpAddr::from(<[u8; 4]>::try_from(&p[16..20]).ok()?),
            ))
        }
        6 if p.len() >= 40 && 40 + usize::from(u16::from_be_bytes([p[4], p[5]])) == p.len() => {
            Some((
                IpAddr::from(<[u8; 16]>::try_from(&p[8..24]).ok()?),
                IpAddr::from(<[u8; 16]>::try_from(&p[24..40]).ok()?),
            ))
        }
        _ => None,
    }
}

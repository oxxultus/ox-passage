//! C adapter. A session belongs to one serial dispatch queue throughout its lifetime.
use boringtun::{
    noise::{Tunn, TunnResult, errors::WireGuardError},
    x25519::{PublicKey, StaticSecret},
};
use passage_core::{Error, Event, LIMIT, Output, Profile, Session, Tunnel, parse};
use std::{
    net::IpAddr,
    panic::{AssertUnwindSafe, catch_unwind},
    ptr, slice,
};

struct Wire(Tunn);
fn map(result: TunnResult<'_>) -> Output<'_> {
    match result {
        TunnResult::Done => Output::Idle,
        TunnResult::Err(WireGuardError::ConnectionExpired) => Output::Expired,
        TunnResult::Err(_) => Output::Drop,
        TunnResult::WriteToNetwork(p) => Output::Network(p),
        TunnResult::WriteToTunnelV4(p, _) | TunnResult::WriteToTunnelV6(p, _) => Output::Device(p),
    }
}
impl Tunnel for Wire {
    fn send<'a>(&mut self, p: &[u8], o: &'a mut [u8]) -> Output<'a> {
        map(self.0.encapsulate(p, o))
    }
    fn receive<'a>(&mut self, ip: IpAddr, p: &[u8], o: &'a mut [u8]) -> Output<'a> {
        map(self.0.decapsulate(Some(ip), p, o))
    }
    fn tick<'a>(&mut self, o: &'a mut [u8]) -> Output<'a> {
        map(self.0.update_timers(o))
    }
    fn handshake<'a>(&mut self, o: &'a mut [u8]) -> Output<'a> {
        map(self.0.format_handshake_initiation(o, true))
    }
}
pub struct PassageSession(Session<Wire>);
fn checked(bytes: &[u8]) -> Result<Profile, Error> {
    let p = parse(bytes)?;
    let secret = StaticSecret::from(*p.keys.private);
    let public = PublicKey::from(p.keys.public);
    if public == PublicKey::from(&secret) || !secret.diffie_hellman(&public).was_contributory() {
        return Err(Error::Key);
    }
    Ok(p)
}
fn create(p: Profile, ip: IpAddr) -> Result<PassageSession, Error> {
    let wire = Wire(Tunn::new(
        StaticSecret::from(*p.keys.private),
        PublicKey::from(p.keys.public),
        p.keys.psk.as_deref().copied(),
        p.plan.keepalive,
        1,
        None,
    ));
    Ok(PassageSession(Session::new(wire, p.plan, ip)?))
}
#[repr(C)]
pub struct PassageStats {
    pub sent: u64,
    pub received: u64,
    pub age: i64,
    pub rtt: i64,
}
unsafe fn input<'a>(p: *const u8, n: usize) -> Option<&'a [u8]> {
    if n == 0 {
        Some(&[])
    } else if p.is_null() || n > LIMIT {
        None
    } else {
        Some(unsafe { slice::from_raw_parts(p, n) })
    }
}
/// # Safety
/// src and dst must refer to disjoint readable and writable buffers of the supplied lengths.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn passage_inspect(
    src: *const u8,
    n: usize,
    dst: *mut u8,
    cap: usize,
) -> i32 {
    catch_unwind(|| {
        let Some(bytes) = (unsafe { input(src, n) }) else {
            return -(Error::TooLarge as i32);
        };
        let profile = match checked(bytes) {
            Ok(p) => p,
            Err(e) => return -(e as i32),
        };
        let Ok(json) = serde_json::to_vec(&profile.plan) else {
            return -1;
        };
        if dst.is_null() || json.len() > cap {
            return -(Error::TooLarge as i32);
        }
        unsafe { ptr::copy_nonoverlapping(json.as_ptr(), dst, json.len()) };
        json.len() as i32
    })
    .unwrap_or(-1)
}
/// # Safety
/// Both input buffers must be readable for the stated lengths. Free the result exactly once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn passage_create(
    src: *const u8,
    n: usize,
    ip: *const u8,
    len: usize,
) -> *mut PassageSession {
    catch_unwind(|| {
        let bytes = unsafe { input(src, n) }?;
        let remote = std::str::from_utf8(unsafe { input(ip, len) }?)
            .ok()?
            .parse()
            .ok()?;
        Some(Box::into_raw(Box::new(
            create(checked(bytes).ok()?, remote).ok()?,
        )))
    })
    .ok()
    .flatten()
    .unwrap_or(ptr::null_mut())
}
/// # Safety
/// Exclusive session reference. Buffers and kind must be disjoint, valid and writable except src.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn passage_step(
    session: *mut PassageSession,
    op: i32,
    src: *const u8,
    n: usize,
    dst: *mut u8,
    cap: usize,
    kind: *mut i32,
) -> i32 {
    if session.is_null() || dst.is_null() || kind.is_null() || cap < 65568 {
        return -1;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let Some(p) = (unsafe { input(src, n) }) else {
            return -1;
        };
        let event = match op {
            0 => Event::Connect,
            1 => Event::Timer,
            2 => Event::Packet(p),
            3 => Event::Datagram(p),
            _ => return -1,
        };
        let session = unsafe { &mut *session };
        let buf = unsafe { slice::from_raw_parts_mut(dst, 65568) };
        let (k, len) = match session.0.handle(event, buf) {
            Output::Idle | Output::Drop => (0, 0),
            Output::Expired => (4, 0),
            Output::Network(p) => (1, p.len()),
            Output::Device(p) => (if p[0] >> 4 == 4 { 2 } else { 3 }, p.len()),
        };
        unsafe { kind.write(k) };
        len as i32
    }))
    .unwrap_or(-1)
}
/// # Safety
/// Use a live, exclusively held session and a separate writable stats pointer.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn passage_stats(
    session: *const PassageSession,
    out: *mut PassageStats,
) -> bool {
    if session.is_null() || out.is_null() {
        return false;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let (age, sent, received, _, rtt) = unsafe { &*session }.0.tunnel.0.stats();
        unsafe {
            out.write(PassageStats {
                sent: sent as u64,
                received: received as u64,
                age: age.map_or(-1, |v| v.as_secs() as i64),
                rtt: rtt.map_or(-1, i64::from),
            })
        };
    }))
    .is_ok()
}
/// # Safety
/// Pass a pointer returned by passage_create once, after the last operation on it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn passage_free(session: *mut PassageSession) {
    if !session.is_null() {
        drop(unsafe { Box::from_raw(session) })
    }
}

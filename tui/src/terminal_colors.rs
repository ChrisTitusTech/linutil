//! Asks the terminal for its own colours, for the Terminal theme.

use crate::theme::Rgb;
use nix::poll::{poll, PollFd, PollFlags};
use ratatui::crossterm::event::{KeyCode, KeyEvent, KeyModifiers};
use std::{
    fs::File,
    io::{Read, Write},
    os::fd::AsFd,
    time::{Duration, Instant},
};

/// Only a terminal that never answers waits this long: see `QUERY`.
const TIMEOUT: Duration = Duration::from_secs(1);
/// How long answers that arrive after the wait are kept away from the shortcuts.
const LATE_LIMIT: Duration = Duration::from_secs(5);
/// The background, the text and ANSI colours 1 to 6. The device attributes request
/// comes last: terminals generally know it, so its reply ends the wait even where
/// colours cannot be queried. GNU Screen answers it before the colours arrive, which
/// `LateReplies` covers.
const QUERY: &[u8] = b"\x1b]11;?\x1b\\\x1b]10;?\x1b\\\
    \x1b]4;1;?\x1b\\\x1b]4;2;?\x1b\\\x1b]4;3;?\x1b\\\
    \x1b]4;4;?\x1b\\\x1b]4;5;?\x1b\\\x1b]4;6;?\x1b\\\x1b[c";

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct TerminalColors {
    pub background: Option<Rgb>,
    pub text: Option<Rgb>,
    pub red: Option<Rgb>,
    pub green: Option<Rgb>,
    pub yellow: Option<Rgb>,
    pub blue: Option<Rgb>,
    pub magenta: Option<Rgb>,
    pub cyan: Option<Rgb>,
}

/// Raw mode must be on and nothing else may be reading the terminal.
pub fn query() -> (TerminalColors, LateReplies) {
    let reply = read_reply().unwrap_or_default();
    (parse(&reply), LateReplies::after(&reply))
}

/// The bytes received until the last answer or the timeout.
fn read_reply() -> std::io::Result<Vec<u8>> {
    let mut tty = File::options().read(true).write(true).open("/dev/tty")?;
    tty.write_all(QUERY)?;
    let started = Instant::now();
    let mut reply = Vec::new();
    let mut chunk = [0; 1024];
    while !has_device_attributes(&reply) {
        let left = TIMEOUT.saturating_sub(started.elapsed()).as_millis() as u16;
        if left == 0 {
            break;
        }
        let ready = poll(&mut [PollFd::new(tty.as_fd(), PollFlags::POLLIN)], left);
        match ready {
            Ok(0) | Err(nix::errno::Errno::EINTR) => continue,
            Ok(_) => {}
            Err(error) => return Err(error.into()),
        }
        match tty.read(&mut chunk)? {
            0 => break,
            count => reply.extend_from_slice(&chunk[..count]),
        }
    }
    Ok(reply)
}

/// Looks for `ESC [ ? digits c`.
fn has_device_attributes(reply: &[u8]) -> bool {
    reply
        .windows(3)
        .enumerate()
        .filter(|(_, start)| start == b"\x1b[?")
        .any(|(index, _)| {
            reply[index + 3..]
                .iter()
                .find(|byte| !matches!(byte, b'0'..=b'9' | b';'))
                == Some(&b'c')
        })
}

fn parse(reply: &[u8]) -> TerminalColors {
    let mut colors = TerminalColors::default();
    for answer in String::from_utf8_lossy(reply).split("\x1b]").skip(1) {
        let Some((body, _)) = answer.split_once(['\x07', '\x1b']) else {
            continue;
        };
        let Some((name, value)) = body.rsplit_once(';') else {
            continue;
        };
        let color = match name {
            "10" => &mut colors.text,
            "11" => &mut colors.background,
            "4;1" => &mut colors.red,
            "4;2" => &mut colors.green,
            "4;3" => &mut colors.yellow,
            "4;4" => &mut colors.blue,
            "4;5" => &mut colors.magenta,
            "4;6" => &mut colors.cyan,
            _ => continue,
        };
        *color = parse_color(value);
    }
    colors
}

/// `rgb:R/G/B` or `rgba:R/G/B/A`, with one to four hexadecimal digits per channel.
fn parse_color(value: &str) -> Option<Rgb> {
    let (format, channels) = value.split_once(':')?;
    let mut channels = channels.split('/').map(|digits| {
        if !(1..=4).contains(&digits.len()) {
            return None;
        }
        let max = (1_u32 << (4 * digits.len())) - 1;
        let value = u32::from_str_radix(digits, 16).ok()?;
        Some(((value * 255 + max / 2) / max) as u8)
    });
    let color = (channels.next()??, channels.next()??, channels.next()??);
    match (format, channels.count()) {
        ("rgb", 0) | ("rgba", 1) => Some(color),
        _ => None,
    }
}

/// OSC prefixes corresponding to `QUERY`, between `ESC ]` and the colour payload.
const OSC_PREFIXES: [&str; 8] = ["10;", "11;", "4;1;", "4;2;", "4;3;", "4;4;", "4;5;", "4;6;"];

enum LateState {
    Outside,
    /// Saw a standalone `ESC` (at the end of `read_reply` or inside a split `ESC \`).
    AfterEsc,
    /// Saw `Alt+]` (or split `ESC` then `]`) and are buffering keys while they match
    /// a prefix in `OSC_PREFIXES`.
    Prefix(Vec<KeyEvent>),
    Inside,
}

/// Drops colour answers that arrive after the wait. They would otherwise be read
/// as key presses, and their digits switch categories.
pub struct LateReplies {
    until: Option<Instant>,
    state: LateState,
}

impl LateReplies {
    pub fn none() -> Self {
        Self {
            until: None,
            state: LateState::Outside,
        }
    }

    /// Expects the rest of `reply`, which may have been cut off inside an answer
    /// or right on a trailing `ESC` before `]` or `\`.
    fn after(reply: &[u8]) -> Self {
        let last = reply.windows(2).rposition(|start| start == b"\x1b]");
        let inside = last.is_some_and(|start| {
            !reply[start + 2..]
                .iter()
                .any(|byte| matches!(byte, b'\x07' | b'\x1b'))
        });
        let state = if inside {
            LateState::Inside
        } else if reply.ends_with(b"\x1b") {
            LateState::AfterEsc
        } else {
            LateState::Outside
        };
        Self {
            until: Some(Instant::now() + LATE_LIMIT),
            state,
        }
    }

    /// Releases any buffered prefix keys once the late-reply window has elapsed.
    pub fn drain_expired(&mut self) -> Vec<KeyEvent> {
        if self.until.is_none_or(|until| Instant::now() >= until) {
            match std::mem::replace(&mut self.state, LateState::Outside) {
                LateState::Prefix(pending) => pending,
                _ => Vec::new(),
            }
        } else {
            Vec::new()
        }
    }

    /// Filters a key event, returning any keys that should be delivered to the app.
    ///
    /// `ESC ]` is read as Alt+] (or `]` after a trailing `ESC`), and the end is
    /// either `ESC \`, read as Alt+\, or a bell, read as Ctrl+G. An `ESC` that arrives
    /// on its own is read as Esc. Keys after Alt+] are buffered until they match one
    /// of the queried OSC prefixes; non-matching keys are replayed.
    pub fn filter(&mut self, key: KeyEvent) -> Vec<KeyEvent> {
        if self.until.is_none_or(|until| Instant::now() >= until) {
            let mut pending = self.drain_expired();
            pending.push(key);
            return pending;
        }

        match std::mem::replace(&mut self.state, LateState::Outside) {
            LateState::Inside => {
                match (key.code, key.modifiers) {
                    (KeyCode::Char('\\'), KeyModifiers::ALT)
                    | (KeyCode::Char('g'), KeyModifiers::CONTROL) => {}
                    (KeyCode::Esc, _) => self.state = LateState::AfterEsc,
                    _ => self.state = LateState::Inside,
                }
                Vec::new()
            }
            LateState::AfterEsc => match (key.code, key.modifiers) {
                (KeyCode::Char('\\'), KeyModifiers::NONE) => Vec::new(),
                (KeyCode::Char(']'), KeyModifiers::NONE) => {
                    self.state = LateState::Prefix(vec![key]);
                    Vec::new()
                }
                _ => self.filter(key),
            },
            LateState::Prefix(mut pending) => match (key.code, key.modifiers) {
                (KeyCode::Char(c), KeyModifiers::NONE) => {
                    let mut candidate: String = pending
                        .iter()
                        .skip(1)
                        .filter_map(|event| match event.code {
                            KeyCode::Char(ch) => Some(ch),
                            _ => None,
                        })
                        .collect();
                    candidate.push(c);
                    if OSC_PREFIXES.contains(&candidate.as_str()) {
                        self.state = LateState::Inside;
                        Vec::new()
                    } else if OSC_PREFIXES
                        .iter()
                        .any(|prefix| prefix.starts_with(&candidate))
                    {
                        pending.push(key);
                        self.state = LateState::Prefix(pending);
                        Vec::new()
                    } else {
                        pending.push(key);
                        pending
                    }
                }
                (KeyCode::Char(']'), KeyModifiers::ALT) => {
                    self.state = LateState::Prefix(vec![key]);
                    pending
                }
                _ => {
                    pending.push(key);
                    pending
                }
            },
            LateState::Outside => {
                if (key.code, key.modifiers) == (KeyCode::Char(']'), KeyModifiers::ALT) {
                    self.state = LateState::Prefix(vec![key]);
                    Vec::new()
                } else {
                    vec![key]
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn replies_are_read_with_either_terminator_and_any_precision() {
        let colors = parse(
            b"x\x1b]11;rgb:2e2e/3434/4040\x1b\\\x1b]10;rgba:d8/de/e9/ff\x07\
              \x1b]4;1;rgb:f/0/8\x1b\\\x1b]4;9;rgb:11/22/33\x1b\\\x1b[?62;4c",
        );
        assert_eq!(
            colors,
            TerminalColors {
                background: Some((0x2e, 0x34, 0x40)),
                text: Some((0xd8, 0xde, 0xe9)),
                red: Some((0xff, 0x00, 0x88)),
                ..TerminalColors::default()
            }
        );
    }

    #[test]
    fn malformed_and_unfinished_replies_are_ignored() {
        for reply in [
            &b""[..],
            b"\x1b]11;rgb:2e2e/3434/4040",
            b"\x1b]11;?\x1b\\",
            b"\x1b]11;rgb:2e/34\x1b\\",
            b"\x1b]11;rgb:2e/34/40/ff\x1b\\",
            b"\x1b]11;rgb:zz/34/40\x1b\\",
            b"\x1b]11;rgb:12345/34/40\x1b\\",
            b"\x1b]11;rgb://\x1b\\",
        ] {
            assert_eq!(parse(reply), TerminalColors::default(), "{reply:?}");
        }
    }

    #[test]
    fn device_attributes_end_the_reply() {
        assert!(has_device_attributes(
            b"\x1b]11;rgb:0/0/0\x1b\\\x1b[?62;22;52c"
        ));
        assert!(has_device_attributes(b"\x1b[?6c"));
        assert!(!has_device_attributes(b"\x1b[?62;22"));
        assert!(!has_device_attributes(b"\x1b[?1;2R"));
        assert!(!has_device_attributes(b"\x1b]11;rgb:cc/cc/cc\x1b\\"));
    }

    #[test]
    fn late_replies_are_dropped_and_other_keys_kept() {
        let key = |c, modifiers| KeyEvent::new(KeyCode::Char(c), modifiers);
        for end in [
            key('\\', KeyModifiers::ALT),
            key('g', KeyModifiers::CONTROL),
            KeyEvent::new(KeyCode::Esc, KeyModifiers::NONE),
        ] {
            for payload in ["11;rgb:2e/34/40", "10;rgb:d8/de/e9", "4;2;rgb:a3/be/8c"] {
                let mut late = LateReplies::after(b"\x1b[?62;22c");
                let one = key('1', KeyModifiers::NONE);
                assert_eq!(late.filter(one), vec![one]);
                assert!(late.filter(key(']', KeyModifiers::ALT)).is_empty());
                for c in payload.chars() {
                    assert!(late.filter(key(c, KeyModifiers::NONE)).is_empty());
                }
                assert!(late.filter(end).is_empty());
                assert_eq!(late.filter(one), vec![one]);
            }
        }
        let alt_bracket = key(']', KeyModifiers::ALT);
        assert_eq!(LateReplies::none().filter(alt_bracket), vec![alt_bracket]);

        // Cut off inside an OSC reply body.
        let mut cut = LateReplies::after(b"\x1b]11;rgb:2e/");
        for c in "34/40".chars() {
            assert!(cut.filter(key(c, KeyModifiers::NONE)).is_empty());
        }
        assert!(cut.filter(key('\\', KeyModifiers::ALT)).is_empty());
        let slash = key('/', KeyModifiers::NONE);
        assert_eq!(cut.filter(slash), vec![slash]);

        // Cut off right on a trailing ESC before `]11;...`.
        let mut split_before_bracket = LateReplies::after(b"\x1b[?6c\x1b");
        for c in "]11;rgb:2e/34/40".chars() {
            assert!(split_before_bracket
                .filter(key(c, KeyModifiers::NONE))
                .is_empty());
        }
        assert!(split_before_bracket
            .filter(key('\\', KeyModifiers::ALT))
            .is_empty());
        let j = key('j', KeyModifiers::NONE);
        assert_eq!(split_before_bracket.filter(j), vec![j]);

        // Cut off right on a trailing ESC before `\` (split ST terminator).
        let mut split_st = LateReplies::after(b"\x1b]11;rgb:2e/34/40\x1b");
        assert!(split_st.filter(key('\\', KeyModifiers::NONE)).is_empty());
        assert_eq!(split_st.filter(j), vec![j]);

        // Trailing ESC followed by a normal keypress does not drop the keypress.
        let mut stray_esc = LateReplies::after(b"\x1b[?6c\x1b");
        assert_eq!(stray_esc.filter(j), vec![j]);

        // User pressing Alt+] followed by normal keys replays buffered keys instead of
        // swallowing input.
        let mut user = LateReplies::after(b"\x1b[?62;22c");
        let q = key('q', KeyModifiers::NONE);
        let ctrl_c = key('c', KeyModifiers::CONTROL);
        assert!(user.filter(alt_bracket).is_empty());
        assert_eq!(user.filter(q), vec![alt_bracket, q]);
        assert_eq!(user.filter(ctrl_c), vec![ctrl_c]);

        // Partial prefix match (`Alt+]` then `'1'`) followed by a non-matching key replays all.
        let one = key('1', KeyModifiers::NONE);
        assert!(user.filter(alt_bracket).is_empty());
        assert!(user.filter(one).is_empty());
        assert_eq!(user.filter(q), vec![alt_bracket, one, q]);

        // Unmatched buffered prefix keys are released on expiry without another keypress,
        // while a recognized OSC reply stays discarded on expiry.
        let mut expiring = LateReplies::after(b"\x1b[?62;22c");
        assert!(expiring.filter(alt_bracket).is_empty());
        assert!(expiring.filter(one).is_empty());
        assert!(expiring.drain_expired().is_empty());
        expiring.until = Some(Instant::now() - Duration::from_secs(1));
        assert_eq!(expiring.drain_expired(), vec![alt_bracket, one]);
        assert!(expiring.drain_expired().is_empty());

        let mut expiring_inside = LateReplies::after(b"\x1b]11;rgb:2e/");
        expiring_inside.until = Some(Instant::now() - Duration::from_secs(1));
        assert!(expiring_inside.drain_expired().is_empty());
    }
}

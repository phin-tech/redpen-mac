//! A patch as rows a native table can draw: each line with its numbers and its syntax colours.

use redpen_core::diffs;
use tree_sitter_highlight::{HighlightConfiguration, HighlightEvent, Highlighter};

#[derive(Debug, Clone, uniffi::Record)]
pub struct DiffFile {
    pub path: String,
    pub added: u32,
    pub removed: u32,
    pub lines: Vec<DiffLine>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum LineKind {
    Hunk,
    Context,
    Added,
    Removed,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct DiffLine {
    pub kind: LineKind,
    pub old: Option<u32>,
    pub new: Option<u32>,
    pub text: String,
    pub spans: Vec<Span>,
}

/// A run of one syntax colour, counted in UTF-16 units as `NSAttributedString` counts.
#[derive(Debug, Clone, Copy, uniffi::Record)]
pub struct Span {
    pub start: u32,
    pub length: u32,
    pub kind: SpanKind,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum SpanKind {
    Keyword,
    String,
    Comment,
    Type,
    Function,
    Constant,
    Attribute,
}

/// The captures asked of a grammar, each with the colour it's drawn in.
const CAPTURES: [(&str, SpanKind); 9] = [
    ("keyword", SpanKind::Keyword),
    ("string", SpanKind::String),
    ("comment", SpanKind::Comment),
    ("type", SpanKind::Type),
    ("constructor", SpanKind::Type),
    ("function", SpanKind::Function),
    ("constant", SpanKind::Constant),
    ("escape", SpanKind::Constant),
    ("attribute", SpanKind::Attribute),
];

/// Only Rust, which is enough to judge how coloured code draws.
fn rust() -> Option<HighlightConfiguration> {
    let mut config = HighlightConfiguration::new(
        tree_sitter_rust::LANGUAGE.into(),
        "rust",
        tree_sitter_rust::HIGHLIGHTS_QUERY,
        "",
        "",
    )
    .ok()?;
    config.configure(&CAPTURES.map(|(name, _)| name));
    Some(config)
}

/// The files of `patch`, in order, each as rows.
#[uniffi::export]
pub fn parse_patch(patch: &str) -> Vec<DiffFile> {
    let rust = rust();
    let mut highlighter = Highlighter::new();
    diffs::sections(patch)
        .into_iter()
        .map(|section| {
            let mut file = file(section.path, section.text);
            if let Some(config) = rust.as_ref().filter(|_| file.path.ends_with(".rs")) {
                highlight(&mut file.lines, config, &mut highlighter);
            }
            file
        })
        .collect()
}

fn file(path: String, text: &str) -> DiffFile {
    let mut file = DiffFile {
        path,
        added: 0,
        removed: 0,
        lines: vec![],
    };
    let (mut old, mut new) = (0u32, 0u32);
    let mut in_hunk = false;
    for line in text.lines() {
        if let Some((from, to)) = hunk_starts(line) {
            (old, new, in_hunk) = (from, to, true);
            file.lines.push(row(LineKind::Hunk, None, None, line));
            continue;
        }
        if !in_hunk {
            continue;
        }
        let Some(mark) = line.chars().next() else {
            continue;
        };
        let rest = &line[mark.len_utf8()..];
        match mark {
            '+' => {
                file.added += 1;
                file.lines
                    .push(row(LineKind::Added, None, Some(new), rest));
                new += 1;
            }
            '-' => {
                file.removed += 1;
                file.lines
                    .push(row(LineKind::Removed, Some(old), None, rest));
                old += 1;
            }
            ' ' => {
                file.lines
                    .push(row(LineKind::Context, Some(old), Some(new), rest));
                old += 1;
                new += 1;
            }
            _ => {}
        }
    }
    file
}

/// The first old and new line numbers of a hunk header, `@@ -12,3 +14,4 @@`.
fn hunk_starts(line: &str) -> Option<(u32, u32)> {
    let mut parts = line.strip_prefix("@@ -")?.split_whitespace();
    let start = |part: &str| part.split(',').next()?.parse().ok();
    let old = start(parts.next()?)?;
    let new = start(parts.next()?.strip_prefix('+')?)?;
    Some((old, new))
}

fn row(kind: LineKind, old: Option<u32>, new: Option<u32>, text: &str) -> DiffLine {
    DiffLine {
        kind,
        old,
        new,
        // Tabs are drawn as spaces, so a line's width is its character count.
        text: text.replace('\t', "    "),
        spans: vec![],
    }
}

/// Colours each hunk, reading its two sides apart so removed code doesn't confuse the parse of what replaced it.
fn highlight(
    lines: &mut [DiffLine],
    config: &HighlightConfiguration,
    highlighter: &mut Highlighter,
) {
    for hunk in lines.split_mut(|line| line.kind == LineKind::Hunk) {
        for skipped in [LineKind::Removed, LineKind::Added] {
            let side: Vec<usize> = (0..hunk.len())
                .filter(|&at| hunk[at].kind != skipped)
                .collect();
            let mut source = String::new();
            let mut starts = vec![];
            for &at in &side {
                starts.push(source.len());
                source.push_str(&hunk[at].text);
                source.push('\n');
            }
            let spans = spans(&source, &starts, config, highlighter);
            for (at, spans) in side.into_iter().zip(spans) {
                hunk[at].spans = spans;
            }
        }
    }
}

/// The spans of each line of `source`, whose lines begin at the bytes in `starts`.
fn spans(
    source: &str,
    starts: &[usize],
    config: &HighlightConfiguration,
    highlighter: &mut Highlighter,
) -> Vec<Vec<Span>> {
    let mut found = vec![vec![]; starts.len()];
    let Ok(events) = highlighter.highlight(config, source.as_bytes(), None, |_| None) else {
        return found;
    };
    let mut open: Vec<SpanKind> = vec![];
    for event in events.flatten() {
        match event {
            HighlightEvent::HighlightStart(highlight) => open.push(CAPTURES[highlight.0].1),
            HighlightEvent::HighlightEnd => {
                open.pop();
            }
            HighlightEvent::Source { start, end } => {
                let Some(&kind) = open.last() else { continue };
                let mut line = starts.partition_point(|&at| at <= start).saturating_sub(1);
                while line < starts.len() && starts[line] < end {
                    let line_end = starts.get(line + 1).copied().unwrap_or(source.len()) - 1;
                    let (from, to) = (start.max(starts[line]), end.min(line_end));
                    if from < to {
                        let utf16 = |text: &str| text.encode_utf16().count() as u32;
                        found[line].push(Span {
                            start: utf16(&source[starts[line]..from]),
                            length: utf16(&source[from..to]),
                            kind,
                        });
                    }
                    line += 1;
                }
            }
        }
    }
    found
}

#[cfg(test)]
mod tests {
    use super::{LineKind, SpanKind, parse_patch};

    const PATCH: &str = "diff --git a/src/pool.rs b/src/pool.rs
--- a/src/pool.rs
+++ b/src/pool.rs
@@ -3,2 +3,3 @@ impl Pool {
 // é
-let a = 1;
+let a = \"two\";
+let b = 3;
";

    #[test]
    fn each_line_keeps_its_numbers_on_both_sides() {
        let files = parse_patch(PATCH);
        let numbers: Vec<_> = files[0]
            .lines
            .iter()
            .map(|line| (line.kind, line.old, line.new))
            .collect();
        assert_eq!(
            numbers,
            [
                (LineKind::Hunk, None, None),
                (LineKind::Context, Some(3), Some(3)),
                (LineKind::Removed, Some(4), None),
                (LineKind::Added, None, Some(4)),
                (LineKind::Added, None, Some(5)),
            ]
        );
        assert_eq!((files[0].added, files[0].removed), (2, 1));
    }

    #[test]
    fn syntax_colours_are_counted_as_a_mac_counts_text() {
        let files = parse_patch(PATCH);
        let comment = files[0].lines[1].spans[0];
        assert_eq!(comment.kind, SpanKind::Comment);
        // Four characters, though the é is two bytes.
        assert_eq!((comment.start, comment.length), (0, 4));
        assert!(
            files[0].lines[3]
                .spans
                .iter()
                .any(|span| span.kind == SpanKind::String)
        );
    }
}

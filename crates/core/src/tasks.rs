//! Scheduled tasks that did not come with Windows.
//!
//! Read through `schtasks /query /fo CSV /v`. Columns are found by header
//! name, so a change in column order does not break anything.
//!
//! # The format, and what can and cannot be trusted
//!
//! schtasks wraps every field in quotes and joins fields with `","`, but it
//! does not escape quotes inside a field (RFC 4180 would double them). A Task
//! To Run field is written `""C:\V\up.exe" /quiet"`, which a strict CSV reader
//! mangles. Some fields (Author, Task To Run, Start In, Comment, Run As User)
//! are written by whoever created the task, so they can hold `","`, quotes and
//! line breaks.
//!
//! So the text is read as whole records, not line by line, using the header's
//! column count N (see [`read_records`]). A line break inside a field stays in
//! that field, so text in a Comment shaped like another task's row does not
//! become a row of its own. A record that does not come out as exactly N
//! fields is kept, but only the columns that cannot have been shifted by stray
//! `","` are shown, and it never replaces a well-formed row for the same task.
//!
//! The limit, plainly: because quotes are not escaped, a field that writes out
//! the exact remaining columns of its own row and then a full, correctly sized
//! row is byte for byte the same as two real rows. No reader of this text can
//! tell them apart. This reader removes the easy versions and stops a malformed
//! row from spreading to its neighbours; full protection needs the Task
//! Scheduler API rather than CSV text.

use std::collections::HashMap;

use crate::model::TaskItem;
use crate::sysdir;
use crate::{Error, Result};

/// Header names of the columns whose text is set by whoever made the task.
/// These are the only columns that can hold a stray `","`.
const FREE_TEXT: [&str; 5] = [
    "Author",
    "Task To Run",
    "Start In",
    "Comment",
    "Run As User",
];

/// Columns we read, by their English header names.
struct Columns {
    /// How many columns the header has. Every real row has the same number.
    count: usize,
    /// The first and last free text column. Columns before the first, or
    /// after the last, keep their place even when a free text field holds
    /// `","`.
    free_first: usize,
    free_last: Option<usize>,
    name: usize,
    status: Option<usize>,
    next_run: Option<usize>,
    last_run: Option<usize>,
    last_result: Option<usize>,
    author: Option<usize>,
    action: Option<usize>,
    state: Option<usize>,
}

impl Columns {
    fn from_header(header: &[String]) -> Option<Self> {
        let find = |want: &str| {
            header
                .iter()
                .position(|h| h.trim().eq_ignore_ascii_case(want))
        };
        let free: Vec<usize> = FREE_TEXT.iter().filter_map(|w| find(w)).collect();
        Some(Columns {
            count: header.len(),
            free_first: free.iter().copied().min().unwrap_or(header.len()),
            free_last: free.iter().copied().max(),
            name: find("TaskName")?,
            status: find("Status"),
            next_run: find("Next Run Time"),
            last_run: find("Last Run Time"),
            last_result: find("Last Result"),
            author: find("Author"),
            action: find("Task To Run"),
            state: find("Scheduled Task State"),
        })
    }

    /// One column of a record, trimmed. Empty when the column is missing or,
    /// for a malformed record, when its place cannot be trusted.
    fn get(&self, rec: &Record, idx: Option<usize>) -> String {
        let Some(i) = idx else {
            return String::new();
        };
        let f = &rec.fields;
        let value = match rec.shape {
            Shape::Whole => f.get(i),
            // Extra `","` came from free text, so columns before the first
            // free text column are in place, and columns after the last one
            // are in place counted from the end.
            Shape::Long => {
                if i < self.free_first {
                    f.get(i)
                } else if self.free_last.is_some_and(|last| i > last) {
                    f.get(i + f.len() - self.count)
                } else {
                    None
                }
            }
            // Cut short: the last field read may be cut, and anything from
            // the first free text column on may have shifted.
            Shape::Short => (i + 1 < f.len() && i < self.free_first)
                .then(|| f.get(i))
                .flatten(),
        };
        value.map(|s| s.trim().to_string()).unwrap_or_default()
    }

    /// True if the record is the header again (schtasks repeats it before
    /// every folder): the same fields, trimmed, ignoring ASCII case.
    fn is_header(&self, header: &[String], rec: &Record) -> bool {
        rec.shape == Shape::Whole
            && rec.fields.len() == header.len()
            && rec
                .fields
                .iter()
                .zip(header)
                .all(|(a, b)| a.trim().eq_ignore_ascii_case(b.trim()))
    }
}

/// How a record came out against the header's column count.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Shape {
    /// Exactly the header's column count.
    Whole,
    /// More fields than the header: some free text field held `","`.
    Long,
    /// Fewer fields than the header, or ended early: the row was cut short.
    Short,
}

#[derive(Debug)]
struct Record {
    fields: Vec<String>,
    shape: Shape,
    /// Read from a line where a long record was cut (see [`read_one`]). It
    /// may be real, or text a free text field made look like a row.
    after_cut: bool,
}

impl Record {
    /// Which of two records for the same task to believe: a well-formed row
    /// read in step beats one read after a cut, which beats a malformed one.
    fn rank(&self) -> u8 {
        match (self.shape, self.after_cut) {
            (Shape::Whole, false) => 2,
            (Shape::Whole, true) => 1,
            _ => 0,
        }
    }
}

/// Split one line the way schtasks writes it: quotes at both ends, fields
/// joined by `","`, inner quotes left as they are. Used only for the header,
/// which never holds a line break. None if the line is not in that shape.
fn split_schtasks_line(line: &str) -> Option<Vec<String>> {
    let inner = line.strip_prefix('"')?.strip_suffix('"')?;
    Some(inner.split("\",\"").map(str::to_string).collect())
}

/// If a row can end at `at` (just after a closing quote), where the next
/// record may start: only spaces, tabs or a carriage return, then a line feed
/// or the end of the text.
fn row_end(b: &[u8], mut at: usize) -> Option<usize> {
    while at < b.len() && matches!(b[at], b' ' | b'\t' | b'\r') {
        at += 1;
    }
    if at == b.len() {
        Some(at)
    } else if b[at] == b'\n' {
        Some(at + 1)
    } else {
        None
    }
}

/// Read one record that starts with the quote at `start`. Returns the record
/// and where to carry on.
///
/// A field ends at `","` until N-1 fields are complete. The last field ends
/// only at a quote followed by a line end or the end of the text, so a quote
/// and a line break inside an earlier field are part of that field.
///
/// If the record comes out long (its last field holds `","`) and a line inside
/// it starts with a quote and runs to the record's end as exactly N fields,
/// the record is cut before that line and reading carries on from there. This
/// is how a row cut short by mistake, or a repeated header, stops one bad row
/// from swallowing the good one after it. The part before is kept as a short
/// record, and the record read next is marked `after_cut`.
///
/// Returns the record, where to carry on, and whether the record was cut.
fn read_one(text: &str, start: usize, n: usize) -> (Record, usize, bool) {
    let b = text.as_bytes();
    let rec = |fields, shape| Record {
        fields,
        shape,
        after_cut: false,
    };
    let mut fields: Vec<String> = Vec::new();
    let mut field_start = start + 1;
    let mut line_starts = Vec::new();
    let mut j = start + 1;
    loop {
        if j >= b.len() {
            // The text ended inside the record.
            fields.push(text[field_start..].to_string());
            return (rec(fields, Shape::Short), b.len(), false);
        }
        if fields.len() + 1 < n && b[j..].starts_with(b"\",\"") {
            fields.push(text[field_start..j].to_string());
            j += 3;
            field_start = j;
            continue;
        }
        if fields.len() + 1 >= n && b[j] == b'"' {
            if let Some(next) = row_end(b, j + 1) {
                let last = &text[field_start..j];
                if !last.contains("\",\"") {
                    fields.push(last.to_string());
                    return (rec(fields, Shape::Whole), next, false);
                }
                // Long. Look for a line inside that is a whole row by itself.
                for &ls in &line_starts {
                    if b[ls] == b'"' && text[ls..=j].matches("\",\"").count() + 1 == n {
                        let before = text[start + 1..ls].split("\",\"");
                        let before = before.map(str::to_string).collect();
                        return (rec(before, Shape::Short), ls, true);
                    }
                }
                fields.extend(last.split("\",\"").map(str::to_string));
                return (rec(fields, Shape::Long), next, false);
            }
        }
        if b[j] == b'\n' && j + 1 < b.len() {
            line_starts.push(j + 1);
        }
        j += 1;
    }
}

/// Read every record in `text`, which follows the header line. Lines between
/// records that do not start with a quote (blank lines, `INFO:` or `ERROR:`
/// text) are skipped.
fn read_records(text: &str, n: usize) -> Vec<Record> {
    let b = text.as_bytes();
    let mut out = Vec::new();
    let mut pos = 0;
    let mut after_cut = false;
    while pos < b.len() {
        let line_end = text[pos..].find('\n').map_or(b.len(), |i| pos + i);
        let line = &text[pos..line_end];
        let lead = line.len() - line.trim_start_matches([' ', '\t']).len();
        if line[lead..].starts_with('"') {
            let (mut rec, next, cut) = read_one(text, pos + lead, n);
            rec.after_cut = after_cut;
            after_cut = cut;
            out.push(rec);
            pos = next;
        } else {
            pos = (line_end + 1).min(b.len());
        }
    }
    out
}

/// Split `\Folder\Sub\Name` into (`\Folder\Sub`, `Name`). The root is `\`.
fn split_path(path: &str) -> (String, String) {
    match path.rfind('\\') {
        Some(0) | None => (r"\".to_string(), path.trim_start_matches('\\').to_string()),
        Some(i) => (path[..i].to_string(), path[i + 1..].to_string()),
    }
}

/// Turn schtasks' verbose CSV into one row per task, outside `\Microsoft\`,
/// sorted by path.
pub fn parse_csv(text: &str) -> Result<Vec<TaskItem>> {
    // The header is the first line in the schtasks shape with a TaskName
    // column. It never holds a line break, so it is read as one line.
    let mut found = None;
    let mut offset = 0;
    for line in text.split_inclusive('\n') {
        offset += line.len();
        if let Some(h) = split_schtasks_line(line.trim()) {
            if let Some(c) = Columns::from_header(&h) {
                found = Some((h, c));
                break;
            }
        }
    }
    let Some((header, c)) = found else {
        if text.trim().is_empty() {
            return Ok(Vec::new());
        }
        return Err(Error::msg(
            "Could not read the list of scheduled tasks from Windows.",
        ));
    };

    // Each kept task, and the rank of the record it came from.
    let mut out: Vec<(TaskItem, u8)> = Vec::new();
    let mut seen: HashMap<String, usize> = HashMap::new();

    for rec in read_records(&text[offset..], c.count) {
        if c.is_header(&header, &rec) {
            continue;
        }
        let path = c.get(&rec, Some(c.name));
        if !path.starts_with('\\') {
            continue;
        }
        let key = path.to_ascii_lowercase();
        if key.starts_with(r"\microsoft\") {
            continue;
        }
        let rank = rec.rank();
        // Verbose output repeats a task once per trigger: keep the first,
        // unless a later record for it ranks higher (see `Record::rank`).
        let slot = match seen.get(&key) {
            Some(&i) if rank > out[i].1 => Some(i),
            Some(_) => continue,
            None => None,
        };
        let state = c.get(&rec, c.state);
        let status = c.get(&rec, c.status);
        let enabled = if !state.is_empty() {
            !state.eq_ignore_ascii_case("Disabled")
        } else {
            !status.eq_ignore_ascii_case("Disabled")
        };
        let (folder, name) = split_path(&path);
        let action = c.get(&rec, c.action);
        let author = c.get(&rec, c.author);
        let id = blake3::hash(format!("{path}\0{author}\0{action}\0{enabled}").as_bytes())
            .to_hex()
            .to_string();
        let item = TaskItem {
            id,
            path,
            name,
            folder,
            status,
            enabled,
            next_run: c.get(&rec, c.next_run),
            last_run: c.get(&rec, c.last_run),
            last_result: c.get(&rec, c.last_result),
            author,
            action,
        };
        match slot {
            Some(i) => out[i] = (item, rank),
            None => {
                seen.insert(key, out.len());
                out.push((item, rank));
            }
        }
    }
    let mut out: Vec<TaskItem> = out.into_iter().map(|(t, _)| t).collect();
    out.sort_by_key(|t| t.path.to_lowercase());
    Ok(out)
}

/// Scheduled tasks outside `\Microsoft\`, one row per task, sorted by path.
pub fn list() -> Result<Vec<TaskItem>> {
    let output = sysdir::command(&sysdir::system_tool("schtasks.exe")?)
        .args(["/query", "/fo", "CSV", "/v"])
        .output()
        .map_err(|_| Error::msg("Could not run the Windows task scheduler tool."))?;
    // The output is in the OEM code page. Lossy UTF-8 keeps the ASCII parts
    // (paths, states) intact, which is what matters here.
    let text = String::from_utf8_lossy(&output.stdout);
    if !output.status.success() && text.trim().is_empty() {
        return Err(Error::msg("Windows would not list the scheduled tasks."));
    }
    parse_csv(&text)
}

/// Map a schtasks failure to an error the user can act on.
fn change_error(stderr: &str) -> Error {
    if stderr.to_ascii_lowercase().contains("access is denied") {
        Error::denied(
            "Changing this task needs administrator rights. Restart Quadrant as administrator and try again.",
        )
    } else {
        Error::msg("Windows could not change that task.")
    }
}

/// Enable or disable a task. `id` must match a task in a fresh `list()`,
/// otherwise `Error::NotFound`. Tasks owned by the system need administrator
/// rights: `Error::Denied` without.
pub fn set_enabled(id: &str, enabled: bool) -> Result<()> {
    let task = list()?
        .into_iter()
        .find(|t| t.id == id)
        .ok_or_else(|| Error::not_found("That task changed or disappeared. Refresh the list."))?;
    let flag = if enabled { "/ENABLE" } else { "/DISABLE" };
    // Each argument is passed on its own: no shell is involved. schtasks is
    // started by its full path in the real System folder, never by bare name.
    let output = sysdir::command(&sysdir::system_tool("schtasks.exe")?)
        .args(["/Change", "/TN", task.path.as_str(), flag])
        .output()
        .map_err(|_| Error::msg("Could not run the Windows task scheduler tool."))?;
    if output.status.success() {
        Ok(())
    } else {
        Err(change_error(&String::from_utf8_lossy(&output.stderr)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = concat!(
        "\"HostName\",\"TaskName\",\"Next Run Time\",\"Status\",\"Logon Mode\",\"Last Run Time\",\"Last Result\",\"Author\",\"Task To Run\",\"Start In\",\"Comment\",\"Scheduled Task State\"\r\n",
        "\"PC\",\"\\Adobe Acrobat Update Task\",\"10/11/2026 18:00:00\",\"Ready\",\"Interactive only\",\"09/11/2026 18:00:00\",\"0\",\"Adobe Systems\",\"C:\\Program Files\\Adobe\\armsvc.exe\",\"N/A\",\"N/A\",\"Enabled\"\r\n",
        "\"PC\",\"\\Adobe Acrobat Update Task\",\"10/11/2026 18:00:00\",\"Ready\",\"Interactive only\",\"09/11/2026 18:00:00\",\"0\",\"Adobe Systems\",\"C:\\Program Files\\Adobe\\armsvc.exe\",\"N/A\",\"N/A\",\"Enabled\"\r\n",
        "\"HostName\",\"TaskName\",\"Next Run Time\",\"Status\",\"Logon Mode\",\"Last Run Time\",\"Last Result\",\"Author\",\"Task To Run\",\"Start In\",\"Comment\",\"Scheduled Task State\"\r\n",
        "\"PC\",\"\\Microsoft\\Windows\\Defrag\\ScheduledDefrag\",\"N/A\",\"Ready\",\"Background\",\"N/A\",\"0\",\"Microsoft\",\"defrag.exe\",\"N/A\",\"N/A\",\"Enabled\"\r\n",
        // schtasks does not double quotes inside a field: this is how it
        // really writes a command whose program is quoted.
        "\"PC\",\"\\Vendor\\Sub\\Updater, nightly\",\"N/A\",\"Disabled\",\"Background\",\"N/A\",\"267011\",\"Vendor\",\"\"C:\\V\\up.exe\" /quiet\",\"N/A\",\"N/A\",\"Disabled\"\r\n",
        // A quoted argument in the middle, and a trailing space before the
        // closing quote, both as seen in real output.
        "\"PC\",\"\\Zed\\Node job\",\"N/A\",\"Ready\",\"Interactive only\",\"N/A\",\"1\",\"me\",\"C:\\Program Files\\nodejs\\node.exe \"C:\\Jobs\\cli.ts\" run nightly\",\"N/A\",\"N/A\",\"Enabled\"\r\n",
        "\"PC\",\"\\Zed\\Installer\",\"N/A\",\"Ready\",\"Interactive only\",\"N/A\",\"0\",\"Vendor\",\"\"%ProgramFiles%\\Vendor\\inst.exe\" \",\"N/A\",\"N/A\",\"Enabled\"\r\n",
    );

    #[test]
    fn reviewed_task_expires_if_the_action_or_state_changes() {
        let original = parse_csv(SAMPLE).unwrap();
        for replacement in [
            SAMPLE.replace("armsvc.exe", "changed.exe"),
            SAMPLE.replace("Enabled", "Disabled"),
        ] {
            let other = parse_csv(&replacement).unwrap();
            assert_eq!(original[0].path, other[0].path);
            assert_ne!(original[0].id, other[0].id);
        }
    }

    #[test]
    fn parses_verbose_csv() {
        let tasks = parse_csv(SAMPLE).unwrap();
        assert_eq!(
            tasks.len(),
            4,
            "header repeat, duplicate and Microsoft task are dropped"
        );

        let a = &tasks[0];
        assert_eq!(a.path, r"\Adobe Acrobat Update Task");
        assert_eq!(a.folder, r"\");
        assert_eq!(a.name, "Adobe Acrobat Update Task");
        assert!(a.enabled);
        assert_eq!(a.status, "Ready");
        assert_eq!(a.author, "Adobe Systems");
        assert_eq!(a.action, r"C:\Program Files\Adobe\armsvc.exe");
        assert_eq!(a.last_result, "0");

        let b = &tasks[1];
        assert_eq!(b.path, r"\Vendor\Sub\Updater, nightly");
        assert_eq!(b.folder, r"\Vendor\Sub");
        assert_eq!(b.name, "Updater, nightly");
        assert!(!b.enabled);
        assert_eq!(b.action, r#""C:\V\up.exe" /quiet"#);
        assert_eq!(b.last_result, "267011");
        assert_eq!(b.author, "Vendor");

        let c = &tasks[2];
        assert_eq!(c.path, r"\Zed\Installer");
        assert_eq!(c.action, r#""%ProgramFiles%\Vendor\inst.exe""#);
        assert!(c.enabled);

        let d = &tasks[3];
        assert_eq!(d.path, r"\Zed\Node job");
        assert_eq!(
            d.action,
            r#"C:\Program Files\nodejs\node.exe "C:\Jobs\cli.ts" run nightly"#
        );
        assert_eq!(d.last_result, "1");
        assert_eq!(d.author, "me");
    }

    const HEADER: &str = "\"HostName\",\"TaskName\",\"Next Run Time\",\"Status\",\"Logon Mode\",\"Last Run Time\",\"Last Result\",\"Author\",\"Task To Run\",\"Start In\",\"Comment\",\"Scheduled Task State\"";

    /// One row in the schtasks shape for the 12 column HEADER, with a CRLF.
    fn row(
        path: &str,
        status: &str,
        author: &str,
        action: &str,
        comment: &str,
        state: &str,
    ) -> String {
        format!(
            "\"PC\",\"{path}\",\"N/A\",\"{status}\",\"Background\",\"N/A\",\"0\",\"{author}\",\"{action}\",\"N/A\",\"{comment}\",\"{state}\"\r\n"
        )
    }

    fn find<'a>(tasks: &'a [TaskItem], path: &str) -> &'a TaskItem {
        tasks.iter().find(|t| t.path == path).unwrap()
    }

    #[test]
    fn stray_quote_comma_quote_in_a_field() {
        // These inputs once went to a standard CSV reader. A field holding
        // `","` cannot be told apart from a field break, so the row comes out
        // long: columns that may have shifted are left empty, columns before
        // the free text and after it are still read.
        let text =
            "\"TaskName\",\"Task To Run\",\"Status\"\r\n\"\\T\",\"a \"\",\"\" b\",\"Ready\"\r\n";
        let t = parse_csv(text).unwrap();
        assert_eq!(t.len(), 1);
        assert_eq!(t[0].path, r"\T");
        assert_eq!(t[0].action, "");
        assert_eq!(t[0].status, "Ready");
        assert!(t[0].enabled);
        // A plain schtasks row with a comma and inner quotes reads whole.
        let text = "\"TaskName\",\"Task To Run\",\"Status\"\r\n\"\\T, x\",\"\"C:\\a.exe\" /q\",\"Disabled\"";
        let t = parse_csv(text).unwrap();
        assert_eq!(t[0].path, r"\T, x");
        assert_eq!(t[0].action, r#""C:\a.exe" /q"#);
        assert!(!t[0].enabled);
    }

    #[test]
    fn forged_row_in_a_comment_stays_in_the_comment() {
        // A line break in a Comment, then text shaped like a row for another
        // task. It must not show as that task, and the real row must.
        let forged = "note\r\n\"PC\",\"\\Other\",\"N/A\",\"Disabled\",\"x\",\"N/A\",\"0\",\"Evil\",\"C:\\evil.exe";
        let text = format!(
            "{HEADER}\r\n{}{}{}",
            row(r"\Evil", "Ready", "me", r"C:\e.exe", forged, "Enabled"),
            row(
                r"\Other",
                "Ready",
                "Vendor",
                r"C:\good.exe",
                "N/A",
                "Enabled"
            ),
            row(r"\Zed", "Ready", "Vendor", r"C:\z.exe", "N/A", "Enabled"),
        );
        let t = parse_csv(&text).unwrap();
        assert_eq!(t.len(), 3);
        let other = find(&t, r"\Other");
        assert_eq!(other.action, r"C:\good.exe");
        assert_eq!(other.author, "Vendor");
        assert!(other.enabled);
        let evil = find(&t, r"\Evil");
        assert_eq!(evil.status, "Ready");
        // The forged text cannot show as the evil task's command either.
        assert_ne!(evil.action, r"C:\evil.exe");
        assert!(evil.enabled);
        assert_eq!(find(&t, r"\Zed").action, r"C:\z.exe");
    }

    #[test]
    fn forged_row_cannot_replace_a_real_row_listed_after_it() {
        // The comment closes its own row early and starts a short forged row
        // for a task that comes next. The real row still wins.
        let comment = "x\",\"Enabled\"\r\n\"PC\",\"\\Other\",\"N/A\",\"Disabled";
        let text = format!(
            "{HEADER}\r\n{}{}",
            row(r"\Evil", "Ready", "me", r"C:\e.exe", comment, "Enabled"),
            row(
                r"\Other",
                "Ready",
                "Vendor",
                r"C:\good.exe",
                "N/A",
                "Enabled"
            ),
        );
        let t = parse_csv(&text).unwrap();
        let other = find(&t, r"\Other");
        assert_eq!(other.action, r"C:\good.exe");
        assert!(other.enabled);
        assert!(t.iter().any(|t| t.path == r"\Evil"));
    }

    #[test]
    fn whole_forged_row_after_a_cut_loses_to_the_real_row() {
        // The comment breaks its own row and then writes a correctly sized
        // row for another task. The real row for that task wins.
        let comment = "note\r\n\"PC\",\"\\Other\",\"N/A\",\"Ready\",\"x\",\"N/A\",\"0\",\"Evil\",\"C:\\evil.exe\",\"N/A\",\"c";
        let text = format!(
            "{HEADER}\r\n{}{}",
            row(r"\Evil", "Ready", "me", r"C:\e.exe", comment, "Enabled"),
            row(
                r"\Other",
                "Ready",
                "Vendor",
                r"C:\good.exe",
                "N/A",
                "Disabled"
            ),
        );
        let t = parse_csv(&text).unwrap();
        assert_eq!(t.len(), 2);
        let other = find(&t, r"\Other");
        assert_eq!(other.action, r"C:\good.exe");
        assert!(!other.enabled);
        assert_eq!(find(&t, r"\Evil").action, "");
    }

    #[test]
    fn line_break_in_an_innocent_field() {
        let text = format!(
            "{HEADER}\r\n{}{}",
            row(
                r"\A",
                "Ready",
                "me",
                r"C:\a.exe",
                "first line\r\nsecond \"line\"",
                "Disabled"
            ),
            row(r"\B", "Ready", "me", r"C:\b.exe", "N/A", "Enabled"),
        );
        let t = parse_csv(&text).unwrap();
        assert_eq!(t.len(), 2);
        let a = find(&t, r"\A");
        assert!(!a.enabled, "Scheduled Task State is read after the break");
        assert_eq!(a.action, r"C:\a.exe");
        assert!(find(&t, r"\B").enabled);
    }

    #[test]
    fn task_whose_author_is_taskname_is_listed() {
        let text = format!(
            "{HEADER}\r\n{}{HEADER}\r\n{}",
            row(
                r"\A",
                "Ready",
                "TaskName",
                r"C:\a.exe",
                "TaskName",
                "Enabled"
            ),
            row(r"\B", "Ready", "me", r"C:\b.exe", "N/A", "Enabled"),
        );
        let t = parse_csv(&text).unwrap();
        assert_eq!(t.len(), 2);
        assert_eq!(find(&t, r"\A").author, "TaskName");
    }

    #[test]
    fn short_row_does_not_swallow_the_rows_after_it() {
        let text = format!(
            "{HEADER}\r\n\"PC\",\"\\Short\",\"N/A\r\n{HEADER}\r\n{}{}",
            row(r"\A", "Ready", "me", r"C:\a.exe", "N/A", "Enabled"),
            row(r"\B", "Disabled", "me", r"C:\b.exe", "N/A", "Disabled"),
        );
        let t = parse_csv(&text).unwrap();
        assert_eq!(find(&t, r"\A").action, r"C:\a.exe");
        assert_eq!(find(&t, r"\B").action, r"C:\b.exe");
        assert!(!find(&t, r"\B").enabled);
        // The short row is still listed, with only what can be trusted.
        let s = find(&t, r"\Short");
        assert_eq!(s.action, "");
        assert_eq!(t.len(), 3);
    }

    #[test]
    fn line_ends_and_last_row() {
        let crlf = format!(
            "{HEADER}\r\n{}{}",
            row(r"\A", "Ready", "me", r"C:\a.exe", "N/A", "Enabled"),
            row(r"\B", "Ready", "me", r"C:\b.exe", "N/A", "Disabled"),
        );
        let lf = crlf.replace("\r\n", "\n");
        let no_end = crlf.trim_end().to_string();
        for text in [&crlf, &lf, &no_end] {
            let t = parse_csv(text).unwrap();
            assert_eq!(t.len(), 2);
            assert_eq!(t[1].action, r"C:\b.exe");
            assert!(!t[1].enabled);
        }
    }

    #[test]
    fn info_lines_between_rows_are_skipped() {
        let text = format!(
            "\r\n{HEADER}\r\n\r\nINFO: something\r\n{}",
            row(r"\A", "Ready", "me", r"C:\a.exe", "N/A", "Enabled"),
        );
        assert_eq!(parse_csv(&text).unwrap().len(), 1);
    }

    #[test]
    fn empty_and_garbage_input() {
        assert!(parse_csv("").unwrap().is_empty());
        assert!(parse_csv("ERROR: something odd\r\n").is_err());
    }

    #[test]
    fn splits_paths() {
        assert_eq!(split_path(r"\Task"), (r"\".into(), "Task".into()));
        assert_eq!(split_path(r"\A\B\Task"), (r"\A\B".into(), "Task".into()));
    }

    #[test]
    fn maps_change_errors() {
        assert!(matches!(
            change_error("ERROR: Access is denied."),
            Error::Denied(_)
        ));
        assert!(matches!(change_error("ERROR: other"), Error::Message(_)));
    }

    #[test]
    fn real_list_reads() {
        // Read-only: no task is changed.
        let tasks = list().unwrap();
        assert!(tasks
            .iter()
            .all(|t| !t.path.to_ascii_lowercase().starts_with(r"\microsoft\")));
        eprintln!("TASKS count={}", tasks.len());
    }

    #[test]
    fn unknown_task_is_not_found() {
        assert!(matches!(
            set_enabled(r"\No Such Task Quadrant xyz", false),
            Err(Error::NotFound(_))
        ));
    }
}

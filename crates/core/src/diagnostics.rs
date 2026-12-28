//! Short, user-requested performance readings. Nothing runs between checks.

mod counters;
#[cfg(test)]
mod tests;

use std::collections::{BTreeMap, HashMap};
use std::time::{Duration, Instant};

use serde::Serialize;
use sysinfo::{MemoryRefreshKind, ProcessRefreshKind, ProcessesToUpdate, System};
use windows::Win32::System::Threading::{GetActiveProcessorCount, ALL_PROCESSOR_GROUPS};

use crate::util::now_unix;
use crate::{Ctx, Error, Result};

const INTERVALS: usize = 5;
const INTERVAL: Duration = Duration::from_secs(2);
const HIGH_CPU: f64 = 85.0;
const TOP: usize = 5;

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CpuUser {
    pub name: String,
    pub cpu_percent: f64,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MemoryUser {
    pub name: String,
    pub memory_bytes: u64,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DiagnosticReport {
    pub scanned_at: i64,
    pub elapsed_ms: u64,
    pub samples: usize,
    pub cpu_percent: Option<f64>,
    pub peak_cpu_percent: Option<f64>,
    pub high_cpu_samples: Option<usize>,
    pub memory_percent: Option<f64>,
    pub disk_read_bytes_per_sec: Option<f64>,
    pub disk_write_bytes_per_sec: Option<f64>,
    pub quadrant_cpu_percent: Option<f64>,
    pub quadrant_memory_bytes: Option<u64>,
    pub top_cpu: Vec<CpuUser>,
    pub top_memory: Vec<MemoryUser>,
}

#[derive(Default, Clone, Copy)]
struct Reading {
    cpu: Option<f64>,
    read: Option<f64>,
    write: Option<f64>,
}

struct Process {
    name: String,
    started: u64,
    cpu_ms: u64,
    memory: u64,
}

#[derive(Default)]
struct Snapshot {
    processes: HashMap<u32, Process>,
    memory_percent: Option<f64>,
}

fn snapshot() -> Snapshot {
    let Ok(mut system) = System::new() else {
        return Snapshot::default();
    };
    // Only ask for CPU time and working sets. Do not collect command lines,
    // paths, environments or network addresses for a performance check.
    system.refresh_processes_specifics(
        ProcessesToUpdate::All,
        true,
        ProcessRefreshKind::nothing().with_cpu().with_memory(),
    );
    system.refresh_memory_specifics(MemoryRefreshKind::nothing().with_ram());
    let total = system.total_memory();
    let memory_percent = (total > 0 && system.available_memory() <= total)
        .then(|| 100.0 * system.used_memory() as f64 / total as f64);
    let processes = system
        .processes()
        .values()
        // PID 0 is idle time. An inaccessible process has no start time.
        .filter(|p| p.pid().as_u32() != 0 && p.start_time() != 0 && !p.name().is_empty())
        .map(|p| {
            (
                p.pid().as_u32(),
                Process {
                    name: p.name().to_string_lossy().into_owned(),
                    started: p.start_time(),
                    cpu_ms: p.accumulated_cpu_time(),
                    memory: p.memory(),
                },
            )
        })
        .collect();
    Snapshot {
        processes,
        memory_percent,
    }
}

/// A gap invalidates that counter's average. Other counters remain usable.
fn average(readings: &[Reading], get: impl Fn(&Reading) -> Option<f64>) -> Option<f64> {
    let sum: f64 = readings.iter().map(get).sum::<Option<_>>()?;
    (!readings.is_empty() && sum.is_finite()).then(|| sum / readings.len() as f64)
}

fn summarise(
    start: &Snapshot,
    end: &Snapshot,
    readings: &[Reading],
    elapsed_ms: u64,
    logical_cpus: u32,
    own_pid: u32,
) -> DiagnosticReport {
    let mut cpu_by_name = BTreeMap::<&str, f64>::new();
    let mut memory_by_name = BTreeMap::<&str, u64>::new();
    let mut quadrant_cpu_percent = None;
    let mut quadrant_memory_bytes = None;

    // A process may use several cores. Report its share of the whole PC.
    // Use accumulated CPU time deltas, since the first instantaneous reading
    // for a newly observed process does not represent this interval.
    let capacity = elapsed_ms as f64 * f64::from(logical_cpus);
    for (&pid, process) in &end.processes {
        if process.memory > 0 {
            let bytes = memory_by_name.entry(&process.name).or_default();
            *bytes = bytes.saturating_add(process.memory);
            if pid == own_pid {
                quadrant_memory_bytes = Some(process.memory);
            }
        }
        let Some(previous) = start.processes.get(&pid) else {
            continue;
        };
        if capacity == 0.0 || process.started != previous.started || process.name != previous.name {
            continue;
        }
        let Some(ms) = process.cpu_ms.checked_sub(previous.cpu_ms) else {
            continue;
        };
        let cpu = (100.0 * ms as f64 / capacity).min(100.0);
        if pid == own_pid {
            quadrant_cpu_percent = Some(cpu);
        }
        if cpu > 0.0 {
            *cpu_by_name.entry(&process.name).or_default() += cpu;
        }
    }
    let mut top_cpu: Vec<_> = cpu_by_name
        .into_iter()
        .map(|(name, cpu)| CpuUser {
            name: name.into(),
            cpu_percent: cpu.min(100.0),
        })
        .collect();
    top_cpu.sort_by(|a, b| b.cpu_percent.total_cmp(&a.cpu_percent));
    top_cpu.truncate(TOP);

    let mut top_memory: Vec<_> = memory_by_name
        .into_iter()
        .map(|(name, memory_bytes)| MemoryUser {
            name: name.into(),
            memory_bytes,
        })
        .collect();
    top_memory.sort_by_key(|m| std::cmp::Reverse(m.memory_bytes));
    top_memory.truncate(TOP);

    let cpu_percent = average(readings, |r| r.cpu);
    let peak_cpu_percent =
        cpu_percent.and_then(|_| readings.iter().filter_map(|r| r.cpu).reduce(f64::max));
    let high_cpu_samples = cpu_percent.map(|_| {
        readings
            .iter()
            .filter_map(|r| r.cpu)
            .filter(|&n| n >= HIGH_CPU)
            .count()
    });

    DiagnosticReport {
        scanned_at: now_unix(),
        elapsed_ms,
        samples: readings.len(),
        cpu_percent,
        peak_cpu_percent,
        high_cpu_samples,
        memory_percent: end.memory_percent,
        disk_read_bytes_per_sec: average(readings, |r| r.read),
        disk_write_bytes_per_sec: average(readings, |r| r.write),
        quadrant_cpu_percent,
        quadrant_memory_bytes,
        top_cpu,
        top_memory,
    }
}

fn check_cancel(ctx: &Ctx) -> Result<()> {
    if ctx.cancelled() {
        Err(Error::Cancelled)
    } else {
        Ok(())
    }
}

fn collect(
    ctx: &Ctx,
    interval: Duration,
    sample: impl Fn() -> Reading,
) -> Result<[Reading; INTERVALS]> {
    let mut readings = [Reading::default(); INTERVALS];
    for (i, reading) in readings.iter_mut().enumerate() {
        ctx.step(
            format!("Measuring performance, reading {} of {INTERVALS}", i + 1),
            i as f32 / INTERVALS as f32,
        );
        let start = Instant::now();
        while let Some(remaining) = interval.checked_sub(start.elapsed()) {
            check_cancel(ctx)?;
            std::thread::sleep(remaining.min(Duration::from_millis(50)));
        }
        check_cancel(ctx)?;
        *reading = sample();
        check_cancel(ctx)?;
    }
    Ok(readings)
}

/// One read-only check. All process snapshots and Windows counters belong
/// to this call. No raw process list or history is saved.
pub fn run(ctx: &Ctx) -> Result<DiagnosticReport> {
    check_cancel(ctx)?;
    ctx.step("Preparing performance counters", 0.0);
    let counters = counters::Counters::open();
    check_cancel(ctx)?;
    let start = snapshot();
    let started = Instant::now();
    let readings = collect(ctx, INTERVAL, || {
        counters.as_ref().map(|c| c.sample()).unwrap_or_default()
    })?;
    let end = snapshot();
    check_cancel(ctx)?;
    // SAFETY: all processor groups is a documented selector. Zero means
    // Windows could not determine CPU capacity, so omit per-process CPU.
    let cpus = unsafe { GetActiveProcessorCount(ALL_PROCESSOR_GROUPS) };
    let report = summarise(
        &start,
        &end,
        &readings,
        started.elapsed().as_millis() as u64,
        cpus,
        std::process::id(),
    );
    ctx.step("Done", 1.0);
    check_cancel(ctx)?;
    Ok(report)
}

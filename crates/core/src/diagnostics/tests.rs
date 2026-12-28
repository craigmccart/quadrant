//! Synthetic timings and process snapshots only. Do not sample the host.

use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};

use super::*;

fn readings(cpu: [f64; INTERVALS]) -> [Reading; INTERVALS] {
    cpu.map(|n| Reading {
        cpu: Some(n),
        read: Some(4096.0),
        write: Some(512.0),
    })
}

fn process(name: &str, started: u64, cpu_ms: u64, memory: u64) -> Process {
    Process {
        name: name.into(),
        started,
        cpu_ms,
        memory,
    }
}

fn sample_report(data: &[Reading]) -> DiagnosticReport {
    summarise(
        &Snapshot::default(),
        &Snapshot::default(),
        data,
        10_000,
        4,
        1,
    )
}

#[test]
fn separates_idle_brief_and_sustained_load() {
    let idle = sample_report(&readings([0.0; INTERVALS]));
    assert_eq!(idle.cpu_percent, Some(0.0));
    assert_eq!(idle.high_cpu_samples, Some(0));
    let spike = sample_report(&readings([10., 10., 95., 10., 10.]));
    assert_eq!(spike.samples, 5);
    assert_eq!(spike.cpu_percent, Some(27.0));
    assert_eq!(spike.peak_cpu_percent, Some(95.0));
    assert_eq!(spike.high_cpu_samples, Some(1));
    let busy = sample_report(&readings([88., 85., 90., 92., 81.]));
    assert_eq!(busy.high_cpu_samples, Some(4));
}

#[test]
fn incomplete_counters_do_not_become_zero_or_poison_other_readings() {
    let mut data = readings([60.; INTERVALS]);
    data[0].read = None;
    data[1].cpu = None;
    let report = sample_report(&data);
    assert_eq!(report.cpu_percent, None);
    assert_eq!(report.high_cpu_samples, None);
    assert_eq!(report.peak_cpu_percent, None);
    assert_eq!(report.memory_percent, None);
    assert_eq!(report.disk_read_bytes_per_sec, None);
    assert_eq!(report.disk_write_bytes_per_sec, Some(512.0));
    assert!(report.top_cpu.is_empty());
    assert!(report.top_memory.is_empty());
    let json = serde_json::to_value(report).unwrap();
    assert!(json["cpuPercent"].is_null());
    assert!(json["diskReadBytesPerSec"].is_null());
    assert_eq!(json["diskWriteBytesPerSec"], 512.);
    assert_eq!(json["elapsedMs"], 10_000);
}

#[test]
fn ranks_matching_processes_by_cpu_share_and_final_working_sets() {
    let mut first = Snapshot::default();
    let mut last = Snapshot::default();
    for pid in 1..=8 {
        let name = format!("{pid}.exe");
        first.processes.insert(pid, process(&name, 1, 1000, 500));
        last.processes.insert(pid, process(&name, 1, 1100, 50));
    }
    first.processes.insert(9, process("8.exe", 1, 500, 300));
    last.processes.insert(9, process("8.exe", 1, 4400, 450));
    last.memory_percent = Some(96.0);
    let report = summarise(&first, &last, &readings([22.; INTERVALS]), 10_000, 4, 7);
    assert_eq!(report.memory_percent, Some(96.0));
    assert_eq!(report.top_cpu.len(), TOP);
    assert_eq!(report.top_cpu[0].name, "8.exe");
    assert_eq!(report.top_cpu[0].cpu_percent, 10.0);
    assert_eq!(report.top_memory.len(), TOP);
    assert_eq!(report.top_memory[0].name, "8.exe");
    assert_eq!(report.top_memory[0].memory_bytes, 500);
    assert_eq!(report.quadrant_cpu_percent, Some(0.25));
    assert_eq!(report.quadrant_memory_bytes, Some(50));
}

#[test]
fn a_new_process_reused_pid_or_counter_reset_cannot_be_a_cpu_finding() {
    let mut first = Snapshot::default();
    let mut last = Snapshot::default();
    first.processes.insert(1, process("A", 1, 1, 10));
    last.processes.insert(1, process("A", 2, 9500, 15));
    first.processes.insert(2, process("B", 1, 1000, 10));
    last.processes.insert(2, process("B", 1, 0, 10));
    last.processes.insert(3, process("New", 2, 1500, 5));
    let report = summarise(&first, &last, &[], 10_000, 4, 1);
    assert!(report.top_cpu.is_empty());
    assert_eq!(report.quadrant_cpu_percent, None);
    assert_eq!(report.top_memory.len(), 3);
}

#[test]
fn cancelled_before_opening_any_real_counter() {
    let cancelled = AtomicBool::new(true);
    let ctx = Ctx::new(&|_| panic!("should not start"), &cancelled);
    assert!(matches!(run(&ctx), Err(Error::Cancelled)));
}

#[test]
fn stops_between_intervals_and_after_the_last_reading() {
    for stop_at in [1, INTERVALS] {
        let cancelled = AtomicBool::new(false);
        let calls = AtomicUsize::new(0);
        let ctx = Ctx::new(&|_| {}, &cancelled);
        let result = collect(&ctx, Duration::ZERO, || {
            if calls.fetch_add(1, Ordering::Relaxed) + 1 == stop_at {
                cancelled.store(true, Ordering::Relaxed);
            }
            Reading::default()
        });
        assert!(matches!(result, Err(Error::Cancelled)));
        assert_eq!(calls.load(Ordering::Relaxed), stop_at);
    }
}

#[test]
fn stops_after_exactly_five_intervals() {
    let calls = AtomicUsize::new(0);
    let result = collect(&Ctx::none(), Duration::ZERO, || {
        calls.fetch_add(1, Ordering::Relaxed);
        Reading::default()
    });
    assert!(result.is_ok());
    assert_eq!(calls.load(Ordering::Relaxed), INTERVALS);
}

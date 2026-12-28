//! Local Windows performance counters. PhysicalDisk measures disk traffic
//! across the PC. Process I/O also includes other devices and network traffic.

use windows::core::{w, PCWSTR};
use windows::Win32::System::Performance::{
    PdhAddEnglishCounterW, PdhCloseQuery, PdhCollectQueryData, PdhGetFormattedCounterValue,
    PdhOpenQueryW, PDH_CSTATUS_NEW_DATA, PDH_CSTATUS_VALID_DATA, PDH_FMT, PDH_FMT_COUNTERVALUE,
    PDH_FMT_DOUBLE, PDH_HCOUNTER, PDH_HQUERY,
};

use super::Reading;

/// These flags are in the Windows SDK's pdh.h but absent from windows 0.62.
/// Request actual bytes/second, without scaling or a cap at 100.
const PDH_FMT_NOSCALE: u32 = 0x1000;
const PDH_FMT_NOCAP100: u32 = 0x8000;

pub(super) struct Counters {
    query: PDH_HQUERY,
    cpu: Option<PDH_HCOUNTER>,
    read: Option<PDH_HCOUNTER>,
    write: Option<PDH_HCOUNTER>,
}

impl Drop for Counters {
    fn drop(&mut self) {
        // SAFETY: this object owns the query and all the counters it contains.
        // Closing the query releases every handle, including on cancellation.
        unsafe { PdhCloseQuery(self.query) };
    }
}

impl Counters {
    pub(super) fn open() -> Option<Self> {
        let mut query = PDH_HQUERY::default();
        // SAFETY: null selects live local performance data. The output
        // pointer refers to a writable handle for the duration of the call.
        if unsafe { PdhOpenQueryW(PCWSTR::null(), 0, &mut query) } != 0 {
            return None;
        }
        let add = |path: PCWSTR| {
            let mut counter = PDH_HCOUNTER::default();
            // SAFETY: the query is open, each path is a static, NUL-terminated
            // literal and counter is a live output variable.
            let status = unsafe { PdhAddEnglishCounterW(query, path, 0, &mut counter) };
            (status == 0).then_some(counter)
        };
        let counters = Self {
            query,
            cpu: add(w!(r"\Processor Information(_Total)\% Processor Time")),
            read: add(w!(r"\PhysicalDisk(_Total)\Disk Read Bytes/sec")),
            write: add(w!(r"\PhysicalDisk(_Total)\Disk Write Bytes/sec")),
        };
        // Rates need an initial reading. This is not one of the intervals.
        counters.collect().then_some(counters)
    }

    fn collect(&self) -> bool {
        // SAFETY: the query remains live while borrowed, on this worker only.
        unsafe { PdhCollectQueryData(self.query) == 0 }
    }

    pub(super) fn sample(&self) -> Reading {
        if !self.collect() {
            return Reading::default();
        }
        let value = |counter: PDH_HCOUNTER| {
            let mut result = PDH_FMT_COUNTERVALUE::default();
            let format = PDH_FMT(PDH_FMT_DOUBLE.0 | PDH_FMT_NOSCALE | PDH_FMT_NOCAP100);
            // SAFETY: the counter belongs to the open query. Read only the
            // requested union member after both success checks.
            unsafe {
                if PdhGetFormattedCounterValue(counter, format, None, &mut result) != 0
                    || !matches!(
                        result.CStatus,
                        PDH_CSTATUS_NEW_DATA | PDH_CSTATUS_VALID_DATA
                    )
                {
                    return None;
                }
                let number = result.Anonymous.doubleValue;
                (number.is_finite() && number >= 0.0).then_some(number)
            }
        };
        Reading {
            cpu: self.cpu.and_then(value).map(|n| n.min(100.0)),
            read: self.read.and_then(value),
            write: self.write.and_then(value),
        }
    }
}

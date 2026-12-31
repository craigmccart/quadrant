//! Quadrant app shell. Owns the window and turns web view calls into calls to
//! `quadrant-core`. No scanning or cleaning logic lives here.
//!
//! Security notes:
//! - The web view can only call the commands listed in `run()`. No Tauri
//!   plugin (file system, shell, HTTP) is exposed to it.
//! - Commands that remove or change things take ids, which the core resolves
//!   against its own allowlists or the scan results kept in `AppState`. A
//!   path sent by the web view is never deleted.
//! - Inference stays local. Only explicit model setup can download a pinned file.

mod chrome;
mod commands;
mod state;

use std::sync::Arc;

use tauri::{Manager, PhysicalSize};

// Compare physical pixels, including the native frame. At high display scaling
// even the minimum window height can put the sidebar and dialog buttons behind
// the taskbar. Maximising uses the work area and keeps the normal resize limits.
fn needs_maximising(outer: PhysicalSize<u32>, work: PhysicalSize<u32>) -> bool {
    work.width > 0 && work.height > 0 && (outer.width > work.width || outer.height > work.height)
}

/// Environment variables that let whoever sets them steer WebView2: open a
/// remote debugging port, swap the browser binary, or move its data folder.
/// Quadrant often runs elevated, so a release build ignores all of them.
#[cfg(not(debug_assertions))]
const WEBVIEW2_OVERRIDES: &[&str] = &[
    "WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS",
    "WEBVIEW2_BROWSER_EXECUTABLE_FOLDER",
    "WEBVIEW2_USER_DATA_FOLDER",
    "WEBVIEW2_RELEASE_CHANNEL_PREFERENCE",
    "WEBVIEW2_CHANNEL_SEARCH_KIND",
    "WEBVIEW2_PIPE_FOR_SCRIPT_DEBUGGER",
    "WEBVIEW2_WAIT_FOR_SCRIPT_DEBUGGER",
];

pub fn run() {
    #[cfg(not(debug_assertions))]
    for name in WEBVIEW2_OVERRIDES {
        std::env::remove_var(name);
    }

    tauri::Builder::default()
        .manage(Arc::new(state::AppState::new()))
        .invoke_handler(tauri::generate_handler![
            commands::app_info,
            commands::app_ready,
            commands::set_theme,
            commands::relaunch_as_admin,
            commands::cancel,
            commands::system_overview,
            commands::system_live,
            commands::diagnose,
            commands::local_model_status,
            commands::local_model_download,
            commands::local_model_remove,
            commands::assistant_ask,
            commands::forget_results,
            commands::health_check,
            commands::clean_scan,
            commands::clean_files,
            commands::clean_run,
            commands::drives,
            commands::disk_scan,
            commands::disk_listing,
            commands::large_scan,
            commands::large_remove,
            commands::dup_scan,
            commands::dup_remove,
            commands::startup_list,
            commands::startup_set,
            commands::programs_list,
            commands::program_uninstall,
            commands::tasks_list,
            commands::task_set,
            commands::network_list,
            commands::security_checks,
            commands::open_known,
            commands::reveal,
            commands::pick_folder,
            commands::ai_status,
            commands::ai_summarise,
            commands::history,
        ])
        .setup(|app| {
            // The window starts hidden and the UI shows it once it has
            // painted, which avoids a white flash. If the UI never reports
            // in, show the window anyway so the user is not left with nothing.
            if let Some(window) = app.get_webview_window("main") {
                chrome::apply(&window, "dark", true);
                // Set the initial state while hidden, before either show path.
                if let (Ok(outer), Ok(Some(monitor))) =
                    (window.outer_size(), window.current_monitor())
                {
                    if needs_maximising(outer, monitor.work_area().size) {
                        let _ = window.maximize();
                    }
                }
                let fallback = window.clone();
                std::thread::spawn(move || {
                    std::thread::sleep(std::time::Duration::from_millis(2500));
                    let _ = fallback.show();
                });
            }
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("Quadrant could not start");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maximises_when_either_edge_would_exceed_the_work_area() {
        let work = PhysicalSize::new(2024, 999);
        // Native window and work area observed at 175% scaling.
        assert!(needs_maximising(PhysicalSize::new(2052, 1111), work));
        assert!(needs_maximising(PhysicalSize::new(1600, 1000), work));
        assert!(needs_maximising(PhysicalSize::new(2025, 900), work));
    }

    #[test]
    fn keeps_normal_size_when_it_fits_or_the_work_area_is_unknown() {
        let window = PhysicalSize::new(1296, 799);
        assert!(!needs_maximising(window, PhysicalSize::new(1920, 1040)));
        assert!(!needs_maximising(window, window));
        assert!(!needs_maximising(window, PhysicalSize::new(0, 600)));
        assert!(!needs_maximising(window, PhysicalSize::new(940, 0)));
        assert!(!needs_maximising(window, PhysicalSize::new(0, 0)));
    }
}

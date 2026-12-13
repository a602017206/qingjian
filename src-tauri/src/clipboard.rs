use serde_json::{json, Value};
use tauri::{Manager, WebviewUrl, WebviewWindow, WebviewWindowBuilder};

pub fn standalone() -> bool {
    std::env::args_os().any(|arg| arg == "--clipboard")
        || std::env::current_exe()
            .ok()
            .and_then(|p| p.file_stem().map(|s| s == "qingjian-clipboard"))
            .unwrap_or(false)
}

#[tauri::command]
pub fn clip_environment(window: WebviewWindow) -> Value {
    if std::env::var("QINGJIAN_DESKTOP_DIAGNOSTICS").as_deref() == Ok("1") {
        eprintln!("桌面验证：剪贴板前端就绪，独立启动={}", standalone());
    }
    json!({"mac":cfg!(target_os="macos"),"primary":window.label()=="main","standalone":standalone()})
}

#[tauri::command]
pub fn clip_dismiss(window: WebviewWindow) -> Result<(), String> {
    if window.label() == "clipboard"
        || standalone()
            && window
                .state::<crate::desktop::DesktopRuntime>()
                .tray
                .load(std::sync::atomic::Ordering::SeqCst)
    {
        window.hide().map_err(|_| "clipWindowError".to_string())?;
    }
    Ok(())
}

#[tauri::command]
pub async fn clip_open(app: tauri::AppHandle, title: String) -> Result<(), String> {
    let label = if standalone() { "main" } else { "clipboard" };
    let window = match app.get_webview_window(label) {
        Some(window) => window,
        None => WebviewWindowBuilder::new(&app, label, WebviewUrl::App("clipboard.html".into()))
            .title(title)
            .inner_size(1100., 430.)
            .min_inner_size(360., 300.)
            .disable_drag_drop_handler()
            .build()
            .map_err(|_| "clipWindowError")?,
    };
    if let Ok(Some(monitor)) = window.current_monitor() {
        let work = monitor.work_area();
        let scale = monitor.scale_factor();
        let height = window.outer_size().map_err(|_| "clipWindowError")?.height;
        let width = (work.size.width as f64 / scale - 24.).max(360.);
        let _ = window.set_size(tauri::LogicalSize::new(
            width,
            window.inner_size().map_err(|_| "clipWindowError")?.height as f64 / scale,
        ));
        let _ = window.set_position(tauri::PhysicalPosition::new(
            work.position.x + (12. * scale) as i32,
            work.position.y + work.size.height.saturating_sub(height) as i32,
        ));
    }
    crate::desktop::show(&app, label);
    Ok(())
}

#[cfg(target_os = "macos")]
mod mac {
    use super::*;
    use std::ffi::{c_char, CStr, CString};
    use std::sync::OnceLock;
    use tauri::Emitter;

    static APP: OnceLock<tauri::AppHandle> = OnceLock::new();
    extern "C" {
        fn qj_clip(input: *const c_char, callback: extern "C" fn(*const c_char)) -> *mut c_char;
        fn qj_clip_free(bytes: *mut c_char);
    }

    extern "C" fn event(raw: *const c_char) {
        if raw.is_null() {
            return;
        }
        // 原生端在回调返回后释放 JSON，仅将解析后的值发送到主窗口。
        if let (Some(app), Ok(item)) = (
            APP.get(),
            serde_json::from_slice::<Value>(unsafe { CStr::from_ptr(raw) }.to_bytes()),
        ) {
            let _ = app.emit_to("main", "qingjian-clip", item);
        }
    }

    fn call(input: Value) -> Result<Value, String> {
        let data = CString::new(input.to_string()).map_err(|_| "clipInvalid")?;
        // qj_clip 返回独立的 UTF-8 缓冲区，拷贝完成后使用配套函数释放。
        let ptr = unsafe { qj_clip(data.as_ptr(), event) };
        if ptr.is_null() {
            return Err("clipInvalid".into());
        }
        let result = serde_json::from_slice(unsafe { CStr::from_ptr(ptr) }.to_bytes());
        unsafe { qj_clip_free(ptr) };
        result.map_err(|_| "clipInvalid".into())
    }

    pub async fn run(window: WebviewWindow, input: Value) -> Result<Value, String> {
        if input["action"] == "ocr" {
            return tauri::async_runtime::spawn_blocking(move || call(input))
                .await
                .map_err(|_| "clipNoText".to_string())?;
        }
        if (input["action"] == "watch" || input["action"] == "stack") && window.label() != "main" {
            return Err("clipInvalid".into());
        }
        APP.get_or_init(|| window.app_handle().clone());
        let (tx, rx) = std::sync::mpsc::sync_channel(1);
        window
            .run_on_main_thread(move || {
                let _ = tx.send(call(input));
            })
            .map_err(|_| "clipInvalid")?;
        tauri::async_runtime::spawn_blocking(move || rx.recv())
            .await
            .map_err(|_| "clipInvalid")?
            .map_err(|_| "clipInvalid")?
    }
}

#[tauri::command]
pub async fn clip_native(window: WebviewWindow, input: Value) -> Result<Value, String> {
    #[cfg(target_os = "macos")]
    return mac::run(window, input).await;
    #[cfg(not(target_os = "macos"))]
    {
        let _ = (window, input);
        Err("clipInvalid".into())
    }
}

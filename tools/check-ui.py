"""Exercise the browser mock only. Requires Python Playwright and Microsoft Edge."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]


class QuietHandler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def check_layout(page, label):
    failures = page.evaluate("""() => {
      const problems = [];
      const action = document.querySelector('.hero-actions .btn-primary');
      const box = action.getBoundingClientRect();
      if (box.bottom > innerHeight || box.right > innerWidth || box.top < 0)
        problems.push('Primary action outside window');
      for (const el of document.querySelectorAll('.hero, .hero-body, .pillar, .drive, .storage, .hero-actions button')) {
        if (el.scrollWidth > el.clientWidth + 1) problems.push(el.className + ' overflows');
      }
      if (document.querySelectorAll('.pillar').length !== 4) problems.push('Missing area');
      return problems;
    }""")
    assert not failures, (label, failures)


def run(browser, url, capture):
    page = browser.new_page(reduced_motion="reduce", viewport={"width": 1280, "height": 760})
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.set_default_timeout(7000)
    page.goto(url)
    button = lambda label: page.get_by_role("button", name=label, exact=True)
    button("Run Health Check").wait_for()
    page.evaluate("document.fonts.ready")
    assert page.evaluate("typeof window.__TAURI__ === 'undefined'")
    check_layout(page, "first use")
    button("Run Health Check").click()
    button("Stop").click()
    button("Run Health Check").wait_for()
    button("Run Health Check").focus()
    page.keyboard.press("Enter")
    button("Review findings").wait_for()
    assert page.locator(".pillar").first.get_attribute("data-pillar") == "security"
    assert page.locator(".hero-actions").get_by_text("Clear", exact=False).count() == 0
    assert page.evaluate("document.activeElement.textContent") == "Review findings"
    for theme in ["dark", "light"]:
        for size in ["standard", "large", "larger"]:
            button("Settings").click()
            page.get_by_text(theme.title(), exact=True).click()
            page.get_by_text(size.title(), exact=True).click()
            button("Health Check").click()
            assert page.locator("html").get_attribute("data-text") == size
            assert page.locator("html").get_attribute("data-theme") == theme
            for width, height in [(940, 600), (1280, 760)]:
                page.set_viewport_size({"width": width, "height": height})
                page.evaluate("document.fonts.ready")
                check_layout(page, (theme, size, width))
                if capture and width == 1280 and size == "standard":
                    page.mouse.move(0, 0)
                    page.screenshot(path=ROOT / "assets" / f"screenshot-{theme}.png")
    print("12 result layouts passed")
    button("Review findings").click()
    page.locator(".check-list").wait_for()
    assert page.locator("dialog").count() == 0
    button("Health Check").click()
    page.locator(".activity summary").click()
    page.locator(".history-list").wait_for()
    assert "31 moved to bin" in page.locator(".history-list").inner_text()
    page.locator('[data-pillar="space"].pillar').click()
    page.locator(".page:visible .page-head .btn-primary").click()
    page.get_by_role("dialog").wait_for()
    page.keyboard.press("Escape")
    assert page.locator(".history-list li").count() == 3
    button("Health Check").click()
    button("Review findings").wait_for()
    button("Settings").click()
    page.get_by_role("switch", name="Leave recent temporary files").click()
    button("Health Check").click()
    button("Run Health Check").wait_for()

    # Start afresh, including a legacy auto-selected model. No implicit connection.
    page.evaluate("""() => localStorage.setItem('quadrant.settings', JSON.stringify({aiModel: 'legacy'}))""")
    page.reload()
    button("Run Health Check").wait_for()
    page.evaluate("""async () => {
      const {api} = await import('./js/api.js');
      const original = api.aiStatus;
      window.lookups = 0;
      api.aiStatus = (...args) => { window.lookups++; return original(...args); };
    }""")
    button("Settings").click()
    button("Licences and notices").click()
    assert "Bill Avery" in page.get_by_role("dialog").inner_text()
    button("Close").click()
    opt_in = page.get_by_role("switch", name="Use a local model")
    assert not opt_in.is_checked()
    opt_in.click()
    assert page.evaluate("window.lookups") == 0
    button("Check").click()
    model = page.get_by_role("combobox", name="Model")
    assert model.input_value() == ""
    model.select_option(index=1)
    assert page.evaluate("window.lookups") == 1
    opt_in.click()
    button("Health Check").click()
    # Check that an in-flight report cannot overwrite a later change.
    page.evaluate("""async () => {
      const {api} = await import('./js/api.js');
      api.healthCheck = () => new Promise(resolve => { window.finish = resolve; });
    }""")
    button("Run Health Check").click()
    page.evaluate("""async () => {
      const {emit} = await import('./js/store.js');
      emit('startupChanged');
      window.finish({});
    }""")
    button("Run Health Check").wait_for()
    # A missing protection result must never produce an all-clear or a numeric score.
    page.evaluate("""async () => {
      const {api} = await import('./js/api.js');
      const {invoke} = await import('./js/mock.js');
      const report = await invoke('health_check');
      report.security = [{id:'a', label:'A', status:'good', summary:'OK', detail:''},
                         {id:'b', label:'B', status:'unknown', summary:'Unknown', detail:''}];
      report.status = 'unknown';
      report.summary = 'Some checks were unavailable';
      for (const p of report.pillars) p.status = p.id === 'security' ? 'unknown' : 'good';
      api.healthCheck = async () => report;
    }""")
    button("Run Health Check").click()
    button("Review findings").wait_for()
    assert page.locator(".dial-number").inner_text() == "–"
    assert "Incomplete" in page.locator(".dial-label").inner_text()
    button("Review findings").click()
    assert "1 could not be read" in page.locator(".page:visible .page-sub").inner_text()
    button("Health Check").click()
    # Receipt totals for a mixed clean must exclude the recycled bytes.
    page.evaluate("""async () => {
      const {showReceipt} = await import('./js/cleanflow.js');
      showReceipt({area:'junk', removed:2, skipped:1, freedBytes:16, elapsedMs:500, items:[
        {label:'Temp', removed:1, skipped:1, freedBytes:16, recycledBytes:0, toRecycleBin:false},
        {label:'Downloads', removed:1, skipped:0, freedBytes:0, recycledBytes:48, toRecycleBin:true}
      ]});
    }""")
    receipt = page.get_by_role("dialog").inner_text()
    assert "16 B" in receipt and "48 B" in receipt and "64 B" not in receipt
    assert "1 skipped" in receipt and "permanently deleted" in receipt and "moved to the Recycle Bin" in receipt
    button("Done").click()
    assert not errors, errors
    page.close()
    print("Cancellation, keyboard, review, receipts, stale results, notices and AI opt-in passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--screenshots", action="store_true", help="Refresh README images")
    args = parser.parse_args()
    handler = partial(QuietHandler, directory=str(ROOT / "ui"))
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
        Thread(target=server.serve_forever, daemon=True).start()
        browser = pw.chromium.launch(channel="msedge")
        try:
            run(browser, f"http://127.0.0.1:{server.server_port}/", args.screenshots)
        finally:
            browser.close()
            server.shutdown()

"""Assistant UI with synthetic results. No native scan, network download or real change."""
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from runpy import run_path
from threading import Thread

from playwright.sync_api import expect, sync_playwright

BASE = Path(__file__).resolve().parent
ui = run_path(str(BASE / "check-ui.py"))
shots = BASE.parent / "target" / "assistant-preview"


def check(browser, url):
    page = browser.new_page(reduced_motion="reduce", viewport={"width": 1280, "height": 760})
    page.set_default_timeout(4500)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(url)
    button = lambda name: page.get_by_role("button", name=name, exact=True)
    button("Ask Quadrant").wait_for()
    assert page.evaluate("typeof window.__TAURI__ === 'undefined'")
    page.evaluate("""async () => {
      const {api} = await import('./js/api.js');
      window.calls = [];
      for (const key of ['startupSet','taskSet','programUninstall','localModelDownload','localModelRemove',
                         'diagnose','dupRemove','largeRemove','clean','openKnown']) {
        const f = api[key];
        api[key] = (...args) => { calls.push(key); return f(...args); };
      }
    }""")
    chat = page.locator(".ask-panel")
    entry = page.get_by_role("textbox", name="Your question")
    last = chat.locator(".ask-turn").last
    active = page.locator(".page:not([hidden])")

    def ask(text):
        entry.fill(text)
        entry.press("Enter")
        expect(last.locator(".ask-question")).to_have_text(text)
        last.locator(".ask-source").wait_for()

    def open_chat():
        page.keyboard.press("Control+/")
        expect(entry).to_be_focused()

    def go(question, label):
        open_chat()
        ask(question)
        last.get_by_role("button", name="Review in " + label, exact=True).click()
        expect(chat).to_be_hidden()

    shots.mkdir(parents=True, exist_ok=True)
    open_chat()
    button("Download model").wait_for()
    for theme in ("dark", "light"):
        for size in ("standard", "larger"):
            page.evaluate("""async ([theme, size]) => {
              const {setSetting} = await import('./js/store.js');
              setSetting('theme',theme); setSetting('text',size);
              await document.fonts.ready;
            }""", [theme, size])
            for width, height in [(940, 600), (1280, 760)]:
                page.set_viewport_size({"width": width, "height": height})
                assert chat.evaluate("""e => e.scrollWidth <= e.clientWidth + 1 &&
                    e.scrollHeight <= e.clientHeight + 1 && e.querySelector('input').getBoundingClientRect().bottom <= innerHeight""")
                page.screenshot(path=shots / f"{theme}-{size}-{width}.png")
    ask("<b>Stop Discord starting with Windows</b>")
    assert last.locator("b").count() == 0
    ask("Can I undo it?")
    assert "Discord" in last.inner_text()
    ask("Yes")
    assert last.locator("button").count() == 0
    assert "Nothing was changed" in last.inner_text()
    button("Clear conversation").click()
    expect(entry).to_be_focused()
    page.keyboard.press("Escape")
    assert page.evaluate("calls") == []
    go("Stop Discord starting with Windows", "Startup")
    item = active.locator(".guided-item")
    expect(item).to_contain_text("Discord")
    expect(item).to_be_focused()
    toggle = item.get_by_role("switch")
    assert toggle.is_checked()
    page.screenshot(path=shots / "guided.png")
    toggle.click()
    button("Cancel").click()
    assert toggle.is_checked() and page.evaluate("calls") == []
    toggle.click()
    button("Switch off").click()
    expect(active.get_by_role("switch", name="Discord starts with Windows")).not_to_be_checked()
    assert page.evaluate("calls.splice(0)") == ["startupSet"]
    page.evaluate("quadrant.navigate('startup',{question:'Discord',startupId:'changed'})")
    active.get_by_text("That entry changed", exact=False).wait_for()
    assert active.locator(".guided-item").count() == 0
    button("Show all").click()
    page.evaluate("quadrant.navigate('startup',{question:'Discord and Spotify'})")
    active.get_by_text("2 matches", exact=False).wait_for()
    assert active.locator(".guided-item").count() == 0
    for q, tool, expected in [
        ("Uninstall Discord", "Programs", "Discord"),
        ("Show Discord network connections", "Network", "Discord"),
        ("Review Adobe Acrobat Update Task", "Scheduled Tasks", "Adobe"),
        ("Check encryption", "Security", "Drive encryption"),
    ]:
        go(q, tool)
        expect(active.locator(".guided-item")).to_contain_text(expected)
    assert page.evaluate("calls") == []
    open_chat()
    ask("Why is my PC slow?")
    last.get_by_role("button", name="Check performance").click()
    active.get_by_text("Viewer.exe", exact=False).first.wait_for()
    assert page.evaluate("calls.splice(0)") == ["diagnose"]
    open_chat()
    ask("What's using my RAM?")
    assert "Viewer.exe" in last.inner_text()
    page.screenshot(path=shots / "result.png")
    last.get_by_role("button", name="Review in System").click()
    expect(active.locator(".diagnostic-ranking .guided-item")).to_have_text("Viewer.exe")
    expect(active.locator(".diagnostic-ranking .guided-item")).to_be_focused()
    open_chat()
    button("Download model").click()
    button("Stop download").click()
    chat.get_by_text("Download stopped", exact=False).wait_for()
    button("Download model").click()
    installed = chat.locator(".model-control strong")
    expect(installed).to_have_text("Local model installed")
    # A verified file can still fail to load, for example when memory is low.
    page.evaluate("""async () => {
      const {api} = await import('./js/api.js');
      const ask = api.assistantAsk;
      api.assistantAsk = async question => {
        api.assistantAsk = ask;
        if (!question.useModel) throw Error("Expected local model request");
        return {...await ask({...question, useModel:false}), fallback:true};
      };
    }""")
    ask("What's using my RAM?")
    expect(last.locator(".ask-source")).to_contain_text("Model unavailable for this question · Built-in guidance")
    expect(installed).to_have_text("Local model installed")
    expect(chat.locator(".model-control")).not_to_contain_text("ready")
    page.screenshot(path=shots / "fallback.png")
    ask("How do I change the model?")
    expect(last.locator(".ask-source")).to_contain_text("Local AI · Checked against app data")
    last.get_by_role("button", name="Review in Settings").click()
    expect(active.locator(".model-control strong")).to_have_text("Local model installed")
    button("Remove model").click()
    page.locator(".dialog").get_by_role("button", name="Remove model").click()
    button("Download model").wait_for()
    assert page.evaluate("calls") == ["localModelDownload","localModelDownload","localModelRemove"]
    assert not errors, errors
    page.close()

    for scenario in ["space", "elevated", "damaged", "unsupported", "failed"]:
        page = browser.new_page(reduced_motion="reduce")
        page.set_default_timeout(4500)
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.goto(url)
        button("Ask Quadrant").wait_for()
        page.evaluate("""async scenario => {
          const {api} = await import('./js/api.js');
          const {app} = await import('./js/store.js');
          const status = await api.localModelStatus();
          if (scenario === 'space') status.freeBytes = status.bytes + 1;
          if (scenario === 'elevated') app.isElevated = true;
          if (scenario === 'damaged') status.installed = true;
          if (scenario === 'unsupported') status.available = false;
          api.localModelStatus = async () => status;
          api.localModelDownload = async () => { throw {message:'Transfer failed'}; };
        }""", scenario)
        chat = page.locator(".ask-panel")
        entry = page.get_by_role("textbox", name="Your question")
        last = chat.locator(".ask-turn").last
        open_chat()
        if scenario == "space":
            expect(button("Download model")).to_be_disabled()
        elif scenario == "damaged":
            button("Remove model").wait_for()
            assert not button("Download model").count()
        elif scenario == "failed":
            button("Download model").click()
            chat.get_by_text("Transfer failed").wait_for()
            expect(button("Download model")).to_be_enabled()
        else:
            chat.get_by_text("Built-in guidance").wait_for()
            assert not button("Download model").count()
        ask("What is using memory?")
        assert "Built-in guidance" in last.inner_text()
        page.keyboard.press("Escape")
        expect(button("Run Health Check")).to_be_enabled()
        page.close()
    assert not errors, errors
    print("Pass: 8 layouts, keyboard, inert input, guided reviews, stale and ambiguous results, confirmation, diagnostics, model setup, cancel, retry, inference fallback and recovery, removal, limited space, elevated, unsupported, damaged and failed setup (Edge mock).")


if __name__ == "__main__":
    handler = partial(ui["QuietHandler"], directory=str(BASE.parent / "ui"))
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
        Thread(target=server.serve_forever, daemon=True).start()
        browser = pw.chromium.launch(channel="msedge")
        try:
            check(browser, f"http://127.0.0.1:{server.server_port}/")
        finally:
            browser.close()
            server.shutdown()

"""Exercise the browser mock only. Requires Python Playwright and Microsoft Edge."""
import argparse
import re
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


def run(browser, url, capture, evidence=None):
    page = browser.new_page(color_scheme="light", reduced_motion="reduce", viewport={"width": 1280, "height": 760})
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.set_default_timeout(7000)
    page.goto(url)
    button = lambda label: page.get_by_role("button", name=label, exact=True)
    button("Run Health Check").wait_for()
    page.evaluate("document.fonts.ready")
    assert page.evaluate("typeof window.__TAURI__ === 'undefined'")
    check_layout(page, "first use")
    # A 1080p laptop at 175% leaves about this much room. All four areas should fit.
    page.set_viewport_size({"width": 1157, "height": 548})
    lowest = page.evaluate("Math.max(...[...document.querySelectorAll('.pillar')].map(el => el.getBoundingClientRect().bottom))")
    assert lowest <= 548, ("Areas run off a short window", lowest)
    page.set_viewport_size({"width": 1280, "height": 760})
    # Reduced motion must not put a transition on inherited text colours.
    assert page.locator("body").evaluate("e => getComputedStyle(e).transitionProperty === 'none'")
    assert page.locator(".hero h1").evaluate("e => getComputedStyle(e).color === getComputedStyle(document.querySelector('.ask-launch')).color")
    if evidence:
        page.screenshot(path=evidence / "first-use.png")
    button("Run Health Check").click()
    button("Stop").click()
    button("Run Health Check").wait_for()
    button("Run Health Check").focus()
    page.keyboard.press("Enter")
    button("Review findings").wait_for()
    assert page.locator(".pillar").first.get_attribute("data-pillar") == "security"
    assert page.locator(".hero-actions").get_by_text("Clear", exact=False).count() == 0
    assert page.evaluate("document.activeElement.textContent") == "Review findings"
    page.locator(".dial").press("Enter")
    assert page.get_by_role("dialog", name="How the score works").locator(".score-breakdown").count() == 4
    page.keyboard.press("Escape")
    assert page.locator(".dial:focus").count() == 1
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
                if evidence and (size, width) in [("larger", 940), ("standard", 1280)]:
                    page.mouse.move(0, 0)
                    page.screenshot(path=evidence / f"Health Check-{theme}-{size}-{width}.png")
                if capture and width == 1280 and size == "standard":
                    page.mouse.move(0, 0)
                    page.screenshot(path=ROOT / "assets" / f"screenshot-{theme}.png")
    print("12 result layouts passed")
    button("Review findings").click()
    page.locator(".check-list").wait_for()
    assert page.locator("dialog[open]").count() == 0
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
      report.security = [{id:'firewall', label:'Firewall', status:'good', summary:'On', detail:''},
                         {id:'smb1', label:'SMB1 file sharing', status:'unknown', summary:'Could not be checked', detail:''}];
      report.status = 'unknown';
      report.summary = 'Some checks were unavailable';
      for (const p of report.pillars) p.status = p.id === 'security' ? 'unknown' : 'good';
      report.pillars.find(p => p.id === 'security').facts = [{label:'Could not check', value:'1 item'}];
      api.healthCheck = async () => report;
    }""")
    button("Run Health Check").click()
    button("Review findings").wait_for()
    assert page.locator(".dial-number").inner_text() == "–"
    assert "Incomplete" in page.locator(".dial-label").inner_text()
    page.locator(".dial").press("Space")
    breakdown = page.get_by_role("dialog", name="Why the score is hidden")
    breakdown.get_by_text("Security · Incomplete", exact=True).wait_for()
    page.keyboard.press("Escape")
    button("Review findings").click()
    assert "1 could not be read" in page.locator(".page:visible .page-sub").inner_text()
    button("Health Check").click()
    # An unreadable check still hides the security score when a known issue takes priority.
    page.evaluate("""async () => {
      const {api} = await import('./js/api.js');
      const report = await api.healthCheck();
      Object.assign(report.security[0], {status:'problem', summary:'Off for public networks'});
      Object.assign(report, {status:'problem', summary:'One area to review'});
      const security = report.pillars.find(p => p.id === 'security');
      Object.assign(security, {status:'problem', score:75});
      security.facts.unshift({label:'Firewall', value:'Off for public networks'});
    }""")
    button("Check again").click()
    page.locator('.pillar[data-pillar="security"]').get_by_text("Problem", exact=True).wait_for()
    assert page.locator(".dial-number").inner_text() == "–"
    page.locator(".dial").press("Space")
    breakdown.get_by_text("Security · Incomplete", exact=True).wait_for()
    assert "Off for public networks" in breakdown.inner_text()
    if evidence:
        page.screenshot(path=evidence / "mixed-protection.png")
    page.keyboard.press("Escape")
    button("Review findings").click()
    assert "Firewall" in page.locator(".page:visible .guided-item").inner_text()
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
    print("Cancellation, keyboard, review, incomplete security scores, receipts, stale results, notices and AI opt-in passed")


def check_tools(browser, url, evidence):
    """Use the browser backend only. Actions below never reach Windows."""
    page = browser.new_page(reduced_motion="reduce", viewport={"width": 1280, "height": 760})
    page.set_default_timeout(12000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(url)
    page.get_by_role("button", name="Run Health Check", exact=True).wait_for()
    assert page.evaluate("typeof window.__TAURI__ === 'undefined'")
    active = page.locator(".page:visible")
    modal = page.locator("dialog[open]")

    def go(label):
        page.locator(".nav-item").get_by_text(label, exact=True).click()
        assert active.get_attribute("aria-label") == label

    def button(label):
        return page.get_by_role("button", name=label, exact=True)

    def inspect(label, capture=True):
        errors_now = page.evaluate("""() => {
          const main = document.querySelector('.page:not([hidden])');
          const dialog = document.querySelector('dialog[open]');
          const nodes = [...main.querySelectorAll('.page-inner,.page-head,.stats,.toolbar,.clean-row,.setting,.dir-row,.controls,.dup-files li,.file-list,.check-row,.panel-head')];
          if (dialog) nodes.push(dialog, ...dialog.querySelectorAll('.dialog-body,.dialog-foot,.review-files li,.ledger-row'));
          return nodes.filter(e => e.scrollWidth > e.clientWidth + 1).map(e => [e.className, e.scrollWidth, e.clientWidth]);
        }""")
        assert not errors_now, (label, errors_now)
        if evidence and capture:
            page.mouse.move(0, 0)
            page.screenshot(path=evidence / (label + ".png"))

    def confirm_dialog(title):
        page.get_by_role("dialog", name=re.compile(title)).wait_for()
        assert page.evaluate("document.activeElement.textContent") == "Cancel"
        assert modal.locator(".dialog-body").get_attribute("tabindex") == "0"
        page.keyboard.press("Shift+Tab")
        assert page.evaluate("document.activeElement.closest('dialog') !== null")

    # Spy on mock calls and record expected selections from the full fixture.
    page.evaluate(r"""async () => {
      const {api, isDesktop} = await import('./js/api.js');
      if (isDesktop) throw new Error('Expected browser mocks');
      window.calls = {};
      for (const key of ['largeRemove','dupRemove','cleanRun','programUninstall','openKnown','cleanScan',
          'diagnose','startupSet','taskSet','relaunchAsAdmin','largeScan','cancel','localModelDownload']) {
        const original = api[key];
        window.calls[key] = [];
        api[key] = (...args) => { calls[key].push(args); return original(...args); };
      }
      const scan = api.dupScan;
      api.dupScan = async (...args) => {
        const data = await scan(...args);
        window.retained = data.groups.map(g => g.files.at(-1));
        window.selected = data.groups.flatMap(g => g.files.slice(0,-1));
        return data;
      };
    }""")
    go("Settings")
    button("Larger").click()
    button("Light").click()
    page.set_viewport_size({"width": 940, "height": 600})
    assert page.evaluate("calls.localModelDownload.length") == 0
    page.get_by_role("switch", name="Leave recent temporary files").click()
    go("Junk Cleaner")
    button("Scan for junk").click()
    button("Show details for Temporary files").wait_for()
    assert page.evaluate("calls.cleanScan[0][1].tempMinAgeHours") == 0
    before = active.get_by_role("checkbox", checked=True).count()
    page.evaluate("quadrant.navigate('junk', {categoryId:'user-temp'})")
    active.get_by_text(re.compile("Previewing the largest")).wait_for()
    assert active.get_by_role("checkbox", checked=True).count() == before
    assert page.evaluate("document.activeElement.dataset.categoryId") == "user-temp"
    inspect("junk-expanded")
    active.locator(".page-head .btn-primary").click()
    confirm_dialog("Clear ")
    assert "including files outside the preview" in modal.inner_text()
    inspect("clean-review")
    page.keyboard.press("Escape")
    assert page.evaluate("calls.cleanRun.length") == 0
    go("Privacy")
    button("Scan for traces").click()
    active.locator(".clean-row").first.wait_for()
    chosen = active.locator(".clean-row:has(input:checked)").evaluate_all("rows => rows.map(r => r.dataset.categoryId)")
    active.locator(".page-head .btn-primary").click()
    confirm_dialog("Clear ")
    assert "original documents" in modal.inner_text()
    button("Clear now").click()
    button("Done").wait_for()
    assert sorted(page.evaluate("calls.cleanRun[0][1]")) == sorted(chosen)
    inspect("privacy-receipt")
    button("Done").click()
    active.locator(".clean-row").first.wait_for()

    # Results arriving after a clean-up describe the wrong set of files.
    for tool, method, label in [("Duplicates", "dupScan", "Find duplicates"),
                                ("Large Files", "largeScan", "Find large files")]:
        go(tool)
        page.evaluate("""async key => {
          const {api} = await import('./js/api.js');
          const original = api[key];
          api[key] = () => new Promise(resolve => {
            api[key] = original;
            window.finishScan = resolve;
          });
        }""", method)
        button(label).click()
        button("Stop").wait_for()
        assert active.locator(".controls").evaluate("e => e.inert")
        page.evaluate("""async () => {
          const {emit} = await import('./js/store.js');
          emit('cleaned', {area:'junk'});
          finishScan({root:'stale', files:[], groups:[]});
        }""")
        active.locator(".empty").wait_for()
        assert "stale" not in active.inner_text()
    button("Find large files").click()
    button("Stop").click()
    active.locator(".empty").wait_for()
    assert ["large"] in page.evaluate("calls.cancel")
    active.get_by_role("combobox", name="Smallest file to list").select_option(index=0)
    button("Find large files").click()
    ticks = active.get_by_role("checkbox")
    ticks.first.wait_for()
    assert page.evaluate("calls.largeScan.at(-1)[1]") == 50 * 1024 * 1024
    paths = [ticks.nth(i).get_attribute("aria-label").removeprefix("Select ") for i in range(9)]
    assert len(set(paths)) == 9
    for i in range(9):
        ticks.nth(i).check()
    active.get_by_role("searchbox").fill("no-match-fixture")
    assert "9 selected files outside" in active.inner_text()
    active.get_by_role("button", name=re.compile("^Move 9 files")).click()
    confirm_dialog("Move 9 files")
    assert sorted(modal.locator(".review-path").all_text_contents()) == sorted(paths)
    inspect("nine-files")
    page.keyboard.press("Escape")
    assert not page.evaluate("calls.largeRemove")
    page.evaluate("quadrant.navigate('large',{fileId: 1})")
    assert active.locator("tr.review-focus:focus").count() == 1
    assert ticks.count() > 9 and active.get_by_role("checkbox", checked=True).count() == 9
    # The dialog renders 200 paths at once. Check the page boundary, keyboard
    # return and literal display of text before backing out of this fixture.
    page.evaluate(r"""async () => {
      const {removeFiles} = await import('./js/removeflow.js');
      const files = Array.from({length:201}, (_,i) => ({
        id:i+1, path:'C:\\Review\\' + i + ' & notes.txt', bytes:1024
      }));
      window.dismissal = removeFiles('large',files);
    }""")
    confirm_dialog("Move 201 files")
    assert modal.locator(".review-path").count() == 200
    button("Next").press("Enter")
    assert modal.locator(".review-path").all_text_contents() == [r"C:\Review\200 & notes.txt"]
    assert button("Next").is_disabled()
    assert modal.locator(".review-files:focus").count() == 1
    button("Previous").click()
    assert modal.locator(".review-path").last.inner_text() == r"C:\Review\199 & notes.txt"
    page.keyboard.press("Escape")
    assert page.evaluate("dismissal") is None and not page.evaluate("calls.largeRemove")
    go("Settings")
    page.get_by_role("switch", name="Use the Recycle Bin").click()
    go("Large Files")
    active.get_by_role("button", name=re.compile("^Delete 9 files")).click()
    confirm_dialog("Delete 9 files")
    assert "cannot be undone" in modal.inner_text()
    button("Cancel").click()
    assert not page.evaluate("calls.largeRemove")
    go("Settings")
    page.get_by_role("switch", name="Use the Recycle Bin").click()
    go("Large Files")
    active.get_by_role("button", name=re.compile("^Move 9 files")).click()
    button("Move to Recycle Bin").click()
    button("Done").wait_for()
    assert page.evaluate("calls.largeRemove[0][0].length === 9 && calls.largeRemove[0][1]")
    assert "9 files moved to the Recycle Bin" in modal.inner_text() and "freed" not in modal.inner_text()
    button("Done").click()
    go("Duplicates")
    button("Find duplicates").click()
    button("Keep the newest of each").wait_for()
    assert active.locator(".dup-group").count() == 60
    ticks.nth(0).focus()
    page.keyboard.press("Space")
    assert ticks.nth(0).is_checked() and ticks.nth(0).evaluate("e => e === document.activeElement")
    ticks.nth(1).click()
    assert not ticks.nth(1).is_checked()
    button("Keep the newest of each").click()
    selected, retained = page.evaluate("[selected,retained]")
    assert len(retained) == 61
    assert "1 selected copy outside" in active.inner_text()
    review = active.get_by_role("button", name=re.compile(f"^Move {len(selected)} copies"))
    review.click()
    confirm_dialog(f"Move {len(selected)} files")
    assert modal.locator(".review-files li.is-going .review-path").all_text_contents() == [f["path"] for f in selected]
    assert modal.locator(".review-files li:not(.is-going) .review-path").all_text_contents() == [f["path"] for f in retained]
    inspect("duplicate-review")
    button("Cancel").click()
    assert not page.evaluate("calls.dupRemove")
    page.evaluate("quadrant.navigate('duplicates',{fileId:retained.at(-1).id})")
    assert active.locator("li.review-focus:focus .path").text_content() == retained[-1]["path"]
    assert active.get_by_role("checkbox", checked=True).count() == len(selected)
    review.click()
    button("Move to Recycle Bin").click()
    button("Done").wait_for()
    assert page.evaluate("calls.dupRemove[0][0]") == [f["id"] for f in selected]
    assert selected[-1]["path"] in modal.inner_text()
    assert f"{len(selected)-1} files moved" in modal.inner_text() and "1 item skipped" in modal.inner_text()
    inspect("partial-duplicate-receipt")
    button("Done").click()
    button("Find duplicates").click()
    active.locator(".dup-group").first.wait_for()
    print("Category scope, filtered file review, duplicate survivors, cancellation and receipts passed")

    go("Disk Map")
    active.locator(".drive-card").first.click()
    active.locator(".dir-row.can-open").first.wait_for()
    assert "partly unread" in active.inner_text() and button("Up").is_disabled()
    active.locator(".dir-row.can-open").first.press("Enter")
    active.locator(".crumbs .here", has_text="Users").wait_for()
    button("Up").click()
    active.locator(".dir-row", has_text="partly unread").wait_for()
    assert button("Up").is_disabled()
    go("Startup")
    startup = active.get_by_role("switch", name=re.compile("Discord"))
    startup.wait_for()
    assert startup.is_checked()
    assert active.locator("input[role=switch]:disabled").count() > 0
    startup.click()
    confirm_dialog("Switch off Discord")
    page.keyboard.press("Escape")
    assert startup.is_checked() and not page.evaluate("calls.startupSet")
    for label, enabled in [("Switch off", False), ("Switch on", True)]:
        startup.click()
        confirm_dialog(label + " Discord")
        button(label).click()
        active.locator("tr" + (":not(.dim)" if enabled else ".dim"), has_text="Discord").wait_for()
        assert startup.is_checked() == enabled
        assert page.evaluate("calls.startupSet.at(-1)[1]") == enabled
    go("Programs")
    active.get_by_role("searchbox").fill("7-Zip")
    button("Uninstall").wait_for()
    assert "24.09" in active.inner_text() and active.locator("tbody tr").count() == 1
    button("Uninstall").click()
    confirm_dialog("Uninstall")
    button("Cancel").click()
    assert not page.evaluate("calls.programUninstall")
    active.get_by_role("searchbox").fill("")
    go("Scheduled Tasks")
    active.get_by_role("searchbox").fill("Adobe Acrobat")
    task = active.get_by_role("switch")
    task.wait_for()
    assert "Succeeded" in active.inner_text()
    task.click()
    confirm_dialog("Switch off")
    button("Cancel").click()
    assert task.is_checked() and not page.evaluate("calls.taskSet")
    for label, enabled in [("Switch off", False), ("Switch on", True)]:
        task.click()
        confirm_dialog(label)
        button(label).click()
        active.locator("tr.dim").wait_for(state="detached" if enabled else "visible")
        assert task.is_checked() == enabled
        assert page.evaluate("calls.taskSet.at(-1)[1]") == enabled
    active.get_by_role("searchbox").fill("")
    # While a list loads, or after it fails, the page must not claim nothing was found.
    page.evaluate("""async () => {
      const {api} = await import('./js/api.js');
      window.held = {};
      for (const name of ['tasksList', 'startupList', 'programsList', 'networkList']) {
        const original = api[name];
        api[name] = () => new Promise((resolve, reject) => { window.held = {resolve: () => resolve(original()), reject}; });
        window.restore = [...(window.restore || []), () => { api[name] = original; }];
      }
    }""")
    for name, search in [("Scheduled Tasks", True), ("Startup", False), ("Programs", True), ("Network", True)]:
        go(name)
        body = active.locator("tbody")
        body.get_by_text("Reading the list from Windows.", exact=True).wait_for()
        if search:
            active.get_by_role("searchbox").fill("zzz")
            page.wait_for_timeout(300)
            assert body.inner_text() == "Reading the list from Windows.", (name, body.inner_text())
            active.get_by_role("searchbox").fill("")
            page.wait_for_timeout(300)
        page.evaluate("held.reject(new Error('Test failure'))")
        body.get_by_text("This list could not be read. Choose Refresh to try again.", exact=True).wait_for()
        button("Refresh").click()
        body.get_by_text("Reading the list from Windows.", exact=True).wait_for()
        page.evaluate("held.resolve()")
        page.wait_for_function("document.querySelectorAll('.page:not([hidden]) tbody tr').length > 1")
    page.evaluate("restore.forEach(run => run())")
    go("Security")
    active.locator(".check-row").first.wait_for()
    assert active.locator(".check-row").count() == 8
    active.locator(".check-row", has_text="Drive encryption").get_by_role("button").click()
    assert page.evaluate("calls.openKnown.at(-1)[0]") == "device-encryption"
    go("Network")
    active.get_by_text("chrome.exe").first.wait_for()
    button("More columns").press("Enter")
    page.wait_for_function("document.querySelector('.page:not([hidden]) .table-scroll').scrollLeft > 0")
    button("Previous columns").click()
    page.wait_for_function("document.querySelector('.page:not([hidden]) .table-scroll').scrollLeft === 0")
    active.get_by_role("searchbox").fill("2a00:")
    assert "[2a00:" in active.inner_text()
    active.get_by_role("searchbox").fill("")
    button("Listening").click()
    assert "Established" not in active.locator("tbody").inner_text()
    button("All").click()
    button("Show connections within this PC").click()
    assert "127.0.0.1" in active.inner_text()
    go("System")
    # Health Check's compact drive row once leaked in here and squashed the names.
    page.get_by_text("free of").locator("visible=true").first.wait_for()
    squashed = page.evaluate("""() => [...document.querySelectorAll('.page:not([hidden]) .drive .drive-name')]
      .filter(el => el.checkVisibility() && el.getBoundingClientRect().height > 2 * parseFloat(getComputedStyle(el).lineHeight))
      .map(el => el.textContent)""")
    assert not squashed, ("Drive names are squashed", squashed)
    active.locator(".live-value", has_text="%").first.wait_for()
    active.locator(".kv dd").first.wait_for()
    button("Check performance").click()
    button("Stop").click()
    active.get_by_text("Check stopped. No results saved.", exact=True).wait_for()
    assert ["diagnose"] in page.evaluate("calls.cancel")
    active.get_by_role("button", name="Check again", exact=True).click()
    active.get_by_text("Viewer.exe", exact=True).first.wait_for()
    assert not page.evaluate("calls.relaunchAsAdmin")
    print("Disk Map, Startup, Programs, Scheduled Tasks, Security, Network and System checks passed")

    # Prior removals invalidate file and category scans.
    for label, start, result in [("Junk Cleaner", "Scan for junk", ".clean-row"),
                                 ("Privacy", "Scan for traces", ".clean-row"),
                                 ("Large Files", "Find large files", ".table")]:
        go(label)
        button(start).click()
        active.locator(result).first.wait_for()

    # Revisit populated tools. The Health Check layout matrix runs separately.
    names = ["Junk Cleaner", "Privacy", "Duplicates", "Large Files", "Disk Map", "Startup",
             "Programs", "Scheduled Tasks", "Security", "Network", "System", "Settings"]
    for label in names:
        go(label)
        for theme in ["dark", "light"]:
            for size in ["standard", "large", "larger"]:
                if label == "Settings":
                    button(theme.title()).click()
                    button(size.title()).click()
                page.evaluate("""async ([theme,size]) => {
                  const {setSetting} = await import('./js/store.js');
                  setSetting('theme', theme); setSetting('text', size);
                  document.querySelector('.page:not([hidden])').scrollTop = 0;
                  await document.fonts.ready;
                }""", [theme, size])
                for width, height in [(940, 600), (1280, 760)]:
                    page.set_viewport_size({"width": width, "height": height})
                    active.evaluate("el => el.scrollTop = 0")
                    inspect(f"{label}-{theme}-{size}-{width}", (size, width) in [("larger", 940), ("standard", 1280)])
    page.emulate_media(forced_colors="active")
    switch = page.get_by_role("switch", name="Use the Recycle Bin")
    switch.focus()
    assert switch.evaluate("e => getComputedStyle(e).appearance === 'auto'")
    inspect("forced-colours")
    assert not errors, errors
    page.close()
    print("144 additional tool and Settings layouts and high contrast controls passed (Edge mock)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--screenshots", action="store_true", help="Refresh README images")
    parser.add_argument("--evidence", type=Path, help="Directory for local mock screenshots")
    args = parser.parse_args()
    handler = partial(QuietHandler, directory=str(ROOT / "ui"))
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
        Thread(target=server.serve_forever, daemon=True).start()
        browser = pw.chromium.launch(channel="msedge")
        try:
            run(browser, f"http://127.0.0.1:{server.server_port}/", args.screenshots, args.evidence)
            check_tools(browser, f"http://127.0.0.1:{server.server_port}/", args.evidence)
        finally:
            browser.close()
            server.shutdown()

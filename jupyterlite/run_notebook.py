"""Run a notebook's cells against a JupyterLite kernel in a headless browser.

Scraping the notebook UI is fragile, so this drives the kernel through
JupyterLab's own services API from inside the page: start the kernel named on
the command line, submit each cell, and collect the IOPub stream/error messages
it sends back. That is the same path the notebook UI takes, minus the DOM.

Usage: python run_notebook.py <url> <kernel-name> <notebook.ipynb> [timeout-s]
"""

import json
import os
import shutil
import sys
import tempfile
import time

from selenium import webdriver
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.chrome.service import Service

url, kernel_name, notebook = sys.argv[1], sys.argv[2], sys.argv[3]
timeout = int(sys.argv[4]) if len(sys.argv) > 4 else 900

cells = [
    "".join(c["source"]) if isinstance(c["source"], list) else c["source"]
    for c in json.load(open(notebook))["cells"]
    if c["cell_type"] == "code"
]

# Runs in the page. Kept as one async function so the driver only has to await a
# single promise; progress is mirrored into window.__progress so a timeout can
# still report how far it got.
SCRIPT = r"""
const [kernelName, cells] = arguments;
const done = arguments[arguments.length - 1];
window.__progress = ["starting"];
(async () => {
  const results = [];
  try {
    const app = window.jupyterapp || window.jupyterlab;
    if (!app) throw new Error("no jupyterapp on window");
    const sm = app.serviceManager;
    await sm.ready;
    window.__progress.push("services ready");
    const kernel = await sm.kernels.startNew({ name: kernelName });
    window.__progress.push("kernel " + kernel.id);
    for (let i = 0; i < cells.length; i++) {
      const out = { cell: i, stdout: "", stderr: "", errors: [], results: [] };
      const future = kernel.requestExecute({ code: cells[i], stop_on_error: false });
      future.onIOPub = (msg) => {
        const t = msg.header.msg_type;
        if (t === "stream") {
          if (msg.content.name === "stdout") out.stdout += msg.content.text;
          else out.stderr += msg.content.text;
        } else if (t === "error") {
          out.errors.push(msg.content.ename + ": " + msg.content.evalue +
                          "\n" + (msg.content.traceback || []).join("\n"));
        } else if (t === "execute_result" || t === "display_data") {
          out.results.push(msg.content.data && msg.content.data["text/plain"]);
        }
      };
      const reply = await future.done;
      out.status = reply.content.status;
      results.push(out);
      window.__progress.push("cell " + i + " -> " + out.status);
    }
    await kernel.shutdown();
    done(JSON.stringify({ ok: true, results }));
  } catch (e) {
    done(JSON.stringify({ ok: false, error: String(e), stack: e && e.stack,
                          results, progress: window.__progress }));
  }
})();
"""

options = Options()
options.add_argument("--headless=new")
options.add_argument("--no-sandbox")
options.add_argument("--disable-dev-shm-usage")
# A fresh profile every run: JupyterLite registers a service worker, and a
# stale one serves the previous build of the site -- which looks exactly like
# the change under test having had no effect.
options.add_argument("--user-data-dir=" + os.environ.get(
    "CHROME_PROFILE", tempfile.mkdtemp(prefix="jlite-profile-")))
options.set_capability("goog:loggingPrefs", {"browser": "ALL"})
# The lab page keeps streaming resources long after it is usable, and the
# default "normal" strategy makes driver.get() block until readyState is
# complete -- which here means minutes of waiting before any script can run.
# "eager" returns at DOMContentLoaded, which is early enough to poll from and
# late enough that a document exists to poll.
options.page_load_strategy = "eager"
# The driver path is given explicitly: Selenium Manager, which would otherwise
# be asked to locate it, is not installed in this environment.
driver = webdriver.Chrome(
    options=options,
    service=Service(executable_path=os.environ.get(
        "CHROMEDRIVER", shutil.which("chromedriver") or "chromedriver")),
)
driver.set_script_timeout(timeout)
# Selenium's own HTTP client also gives up on a command, after 120 s by
# default, and that has nothing to do with the script timeout just set: a long
# compile inside execute_async_script then fails in the driver rather than in
# the page, with a ReadTimeoutError and no cell results at all. The timeout is
# read per request, so raising it on the live connection is enough.
driver.command_executor._client_config.timeout = timeout + 300
try:
    driver.get(url)
    # Wait for the lab shell to publish window.jupyterapp before injecting.
    deadline = time.time() + 180
    while time.time() < deadline:
        if driver.execute_script(
            "return !!(window.jupyterapp || window.jupyterlab)"
        ):
            break
        time.sleep(2)
    else:
        raise SystemExit("timed out waiting for the JupyterLab application")

    raw = driver.execute_async_script(SCRIPT, kernel_name, cells)
    report = json.loads(raw)
    print(json.dumps(report, indent=2))
    logs = driver.get_log("browser") if hasattr(driver, "log_types") else []
    for entry in logs[-40:]:
        print("CONSOLE", entry.get("level"), entry.get("message"), file=sys.stderr)
    sys.exit(0 if report.get("ok") else 1)
finally:
    driver.quit()

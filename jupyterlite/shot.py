import sys, time, json, os
from selenium import webdriver
from selenium.webdriver.chrome.options import Options

url, out = sys.argv[1], sys.argv[2]
wait = float(sys.argv[3]) if len(sys.argv) > 3 else 35

opts = Options()
opts.add_argument("--headless=new")
opts.add_argument("--no-sandbox")
opts.add_argument("--disable-dev-shm-usage")
opts.add_argument("--window-size=1400,900")
opts.add_argument("--user-data-dir=/tmp/claude-1000/s/940916729413/scratchpad/prof")
opts.set_capability("goog:loggingPrefs", {"browser": "ALL"})

d = webdriver.Chrome(options=opts)
try:
    d.get(url)
    time.sleep(wait)
    d.save_screenshot(out)
    for e in d.get_log("browser"):
        print(f"[{e['level']}] {e['message'][:800]}")
    print("---- body text ----")
    print(d.find_element("tag name", "body").text[:4000])
finally:
    d.quit()

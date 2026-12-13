const count = document.querySelector(".repo-stars .stars-count");
const formatCount = new Intl.NumberFormat(document.documentElement.lang);
const repoAPI = "https://api.github.com/repos/ixiehao/ezNTFS";
const snapshotURL = "https://raw.githubusercontent.com/ixiehao/ezNTFS/website-data/stars.json";
const interval = 2 * 60 * 1000;
let nextRefresh = 0;
let apiRetryAt = 0;
let displayedAt = Date.parse(count?.dataset.snapshotAt) || 0;
let refreshing = false;

async function readStars(url, snapshot = false) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 6000);
  try {
    const response = await fetch(url, {
      cache: "no-store",
      credentials: "omit",
      referrerPolicy: "no-referrer",
      signal: controller.signal,
    });
    if (!response.ok) {
      if (!snapshot && (response.status === 403 || response.status === 429)) {
        const delay = Number(response.headers.get("retry-after"));
        const reset = Number(response.headers.get("x-ratelimit-reset")) * 1000;
        const now = Date.now();
        apiRetryAt = Math.max(now + (delay > 0 ? delay * 1000 : 5 * 60 * 1000), reset || 0);
      }
      return false;
    }

    const { stargazers_count: stars, sampled_at: sampledAt } = await response.json();
    const observedAt = snapshot ? Date.parse(sampledAt) : Date.now();
    if (!Number.isSafeInteger(stars) || stars < 0 || !Number.isFinite(observedAt) || observedAt < displayedAt) {
      return false;
    }
    displayedAt = observedAt;
    count.textContent = formatCount.format(stars);
    count.hidden = false;
    if (snapshot) count.title = count.dataset.snapshotLabel;
    else count.removeAttribute("title");
    return true;
  } catch {
    return false;
  } finally {
    clearTimeout(timeout);
  }
}

async function refreshStars() {
  const now = Date.now();
  if (document.hidden || refreshing || now < nextRefresh) return;
  nextRefresh = now + interval;
  refreshing = true;
  try {
    if (now >= apiRetryAt && await readStars(repoAPI)) return;
    await readStars(snapshotURL + "?v=" + Math.floor(now / interval), true);
  } finally {
    refreshing = false;
  }
}

if (count) {
  refreshStars();
  setInterval(refreshStars, interval);
  document.addEventListener("visibilitychange", refreshStars);
  window.addEventListener("online", () => {
    nextRefresh = 0;
    refreshStars();
  });
}

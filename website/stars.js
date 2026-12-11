const count = document.querySelector(".repo-stars .stars-count");
const formatCount = new Intl.NumberFormat(document.documentElement.lang);
const refreshInterval = 5 * 60 * 1000;
let nextRefresh = 0;

async function refreshStars() {
  const now = Date.now();
  if (document.hidden || now < nextRefresh) return;
  nextRefresh = now + refreshInterval;

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8000);
  try {
    const response = await fetch("https://api.github.com/repos/ixiehao/ezNTFS", {
      cache: "no-cache",
      credentials: "omit",
      referrerPolicy: "no-referrer",
      signal: controller.signal,
    });
    if (!response.ok) {
      if (response.status === 403 || response.status === 429) {
        const reset = Number(response.headers.get("x-ratelimit-reset")) * 1000;
        if (Number.isFinite(reset)) nextRefresh = Math.max(nextRefresh, reset);
      }
      return;
    }
    const { stargazers_count: stars } = await response.json();
    if (!Number.isSafeInteger(stars) || stars < 0) return;
    count.textContent = formatCount.format(stars);
    count.hidden = false;
    count.removeAttribute("title");
  } catch {
    // The last known count and the GitHub link stay usable offline.
  } finally {
    clearTimeout(timeout);
  }
}

if (count) {
  refreshStars();
  setInterval(refreshStars, refreshInterval);
  document.addEventListener("visibilitychange", refreshStars);
}

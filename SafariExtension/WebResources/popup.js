document.addEventListener("DOMContentLoaded", async () => {
  const urlLabel = document.getElementById("current-url");
  const openBtn = document.getElementById("open-btn");
  const autoCheckbox = document.getElementById("auto-redirect");

  let activeTab = null;
  try {
    const tabs = await browser.tabs.query({ active: true, currentWindow: true });
    activeTab = tabs[0] || null;
    if (activeTab && activeTab.url) {
      urlLabel.textContent = activeTab.url;
    } else {
      urlLabel.textContent = "Sin enlace activo";
    }
  } catch (e) {
    urlLabel.textContent = "Abrir OnlyFans";
  }

  try {
    const prefs = await browser.storage.local.get({ autoRedirect: false });
    autoCheckbox.checked = Boolean(prefs.autoRedirect);
  } catch (e) {}

  autoCheckbox.addEventListener("change", async () => {
    try {
      await browser.storage.local.set({ autoRedirect: autoCheckbox.checked });
    } catch (e) {}
  });

  openBtn.addEventListener("click", async () => {
    const targetUrl = (activeTab && activeTab.url && activeTab.url.startsWith("http"))
      ? activeTab.url
      : "https://onlyfans.com/";
    const deepLink = "ofclient://open?url=" + encodeURIComponent(targetUrl);

    if (activeTab && activeTab.id) {
      try {
        await browser.tabs.update(activeTab.id, { url: deepLink });
        window.close();
        return;
      } catch (e) {}
    }
    window.location.href = deepLink;
  });
});

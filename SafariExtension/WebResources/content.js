(() => {
  const BANNER_ID = "ofclient-smart-banner-root";
  const DISMISS_KEY = "ofclient_banner_dismissed";
  const REDIRECT_GUARD_KEY = "ofclient_auto_redirect_url";

  function buildDeepLink(url) {
    return "ofclient://open?url=" + encodeURIComponent(url || window.location.href);
  }

  function updateBannerLink() {
    const link = document.querySelector("#" + BANNER_ID + " .ofclient-open-btn");
    if (link) {
      link.setAttribute("href", buildDeepLink(window.location.href));
    }
  }

  function injectBanner() {
    if (window.top !== window.self) return;
    if (sessionStorage.getItem(DISMISS_KEY) === "1") return;
    if (document.getElementById(BANNER_ID)) {
      updateBannerLink();
      return;
    }

    const root = document.createElement("div");
    root.id = BANNER_ID;

    const card = document.createElement("div");
    card.className = "ofclient-banner-card";

    const closeBtn = document.createElement("button");
    closeBtn.type = "button";
    closeBtn.className = "ofclient-close-btn";
    closeBtn.setAttribute("aria-label", "Cerrar aviso");
    closeBtn.textContent = "×";
    closeBtn.addEventListener("click", () => {
      sessionStorage.setItem(DISMISS_KEY, "1");
      root.remove();
    });

    const badge = document.createElement("div");
    badge.className = "ofclient-badge";
    badge.textContent = "OF";

    const textWrap = document.createElement("div");
    textWrap.className = "ofclient-text-wrap";

    const title = document.createElement("div");
    title.className = "ofclient-title";
    title.textContent = "OFClient";

    const subtitle = document.createElement("div");
    subtitle.className = "ofclient-subtitle";
    subtitle.textContent = "Abrir esta página en tu app";

    textWrap.appendChild(title);
    textWrap.appendChild(subtitle);

    const openBtn = document.createElement("a");
    openBtn.className = "ofclient-open-btn";
    openBtn.textContent = "Abrir";
    openBtn.href = buildDeepLink(window.location.href);
    openBtn.addEventListener("click", () => {
      openBtn.href = buildDeepLink(window.location.href);
    });

    card.appendChild(closeBtn);
    card.appendChild(badge);
    card.appendChild(textWrap);
    card.appendChild(openBtn);
    root.appendChild(card);

    (document.body || document.documentElement).appendChild(root);
  }

  function tryAutoRedirect() {
    if (typeof browser === "undefined" || !browser.storage || !browser.storage.local) {
      injectBanner();
      return;
    }

    browser.storage.local.get({ autoRedirect: false }).then((prefs) => {
      const currentUrl = window.location.href;
      if (prefs.autoRedirect && sessionStorage.getItem(REDIRECT_GUARD_KEY) !== currentUrl) {
        sessionStorage.setItem(REDIRECT_GUARD_KEY, currentUrl);
        injectBanner();
        window.location.href = buildDeepLink(currentUrl);
      } else {
        injectBanner();
      }
    }).catch(() => {
      injectBanner();
    });
  }

  const origPushState = history.pushState;
  history.pushState = function () {
    origPushState.apply(this, arguments);
    setTimeout(updateBannerLink, 100);
  };

  const origReplaceState = history.replaceState;
  history.replaceState = function () {
    origReplaceState.apply(this, arguments);
    setTimeout(updateBannerLink, 100);
  };

  window.addEventListener("popstate", () => setTimeout(updateBannerLink, 100));

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", tryAutoRedirect);
  } else {
    tryAutoRedirect();
  }
})();

/* Runs synchronously in <head> to apply saved UI preferences before first paint (no theme flash). */
(function () {
  try {
    var d = document.documentElement;
    var theme = localStorage.getItem("cc_theme") === "light" ? "light" : "dark";
    d.setAttribute("data-theme", theme);
    d.setAttribute("data-density", localStorage.getItem("cc_density") === "compact" ? "compact" : "comfortable");
    if (localStorage.getItem("cc_sb") === "1") d.classList.add("sb-pre");
    var m = document.querySelector('meta[name="theme-color"]');
    if (m) m.setAttribute("content", theme === "light" ? "#f6f7f9" : "#090b10");
  } catch (e) { /* storage blocked */ }
})();

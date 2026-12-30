(async function () {
  document.title = decodeURIComponent(location.search.slice(1));
  const saved = await caches.match("https://preconnect.app/file");
  if (!saved) {
    document.body.textContent = "Open this file again from PreConnect.";
    return;
  }
  const file = new File([await saved.arrayBuffer()], document.title, {
    type: saved.headers.get("content-type"),
  });
  await caches.delete("file");
  if (navigator.maxTouchPoints > 0) {
    const button = document.createElement("button");
    button.textContent = "Open";
    button.onclick = () => navigator.share({ files: [file] }).catch(() => {});
    document.body.append(button);
    return;
  }
  const frame = document.createElement("iframe");
  frame.src = URL.createObjectURL(file);
  document.body.append(frame);
})();

// Project the six front or rear faces from the classic Minecraft skin layout.
export function drawSkin(canvas, image, model, back) {
  const ctx = canvas.getContext("2d");
  ctx.clearRect(0, 0, canvas.width, canvas.height);
  ctx.imageSmoothingEnabled = false;
  const legacy = image.naturalHeight === 32;
  const arms = model === "slim" && !legacy ? 3 : 4;
  function face(u, v, w, h, depth, x, y, mirrored = false) {
    const srcX = u + depth + (back ? depth + w : 0);
    const destX = back ? 16 - x - w : x;
    ctx.save();
    ctx.translate(destX + (mirrored ? w : 0), y);
    if (mirrored) ctx.scale(-1, 1);
    ctx.drawImage(image, srcX, v + depth, w, h, 0, 0, w, h);
    ctx.restore();
  }
  face(0, 0, 8, 8, 8, 4, 0);
  face(16, 16, 8, 12, 4, 4, 8);
  face(40, 16, arms, 12, 4, 4 - arms, 8);
  face(legacy ? 40 : 32, legacy ? 16 : 48, arms, 12, 4, 12, 8, legacy);
  face(0, 16, 4, 12, 4, 4, 20);
  face(legacy ? 0 : 16, legacy ? 16 : 48, 4, 12, 4, 8, 20, legacy);
  face(32, 0, 8, 8, 8, 4, 0);
  if (!legacy) {
    face(16, 32, 8, 12, 4, 4, 8);
    face(40, 32, arms, 12, 4, 4 - arms, 8);
    face(48, 48, arms, 12, 4, 12, 8);
    face(0, 32, 4, 12, 4, 4, 20);
    face(0, 48, 4, 12, 4, 8, 20);
  }
}

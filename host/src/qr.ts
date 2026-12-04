import qrcode from "qrcode-generator";

const QUIET_ZONE = 4;

/**
 * Renders a QR code as Unicode half-blocks (two module rows per text line).
 * Default: light modules are filled blocks, dark modules are spaces.
 * `invert` swaps the two so the code reads correctly on a light terminal background.
 */
export function renderQr(text: string, invert = false): string {
  const qr = qrcode(0, "M");
  qr.addData(text);
  qr.make();
  const modules = qr.getModuleCount();
  const size = modules + 2 * QUIET_ZONE;

  const light = (r: number, c: number): boolean => {
    const row = r - QUIET_ZONE;
    const col = c - QUIET_ZONE;
    const inside = row >= 0 && col >= 0 && row < modules && col < modules;
    const dark = inside && qr.isDark(row, col);
    return invert ? dark : !dark;
  };

  const lines: string[] = [];
  for (let r = 0; r < size; r += 2) {
    let line = "";
    for (let c = 0; c < size; c++) {
      const top = light(r, c);
      const bottom = light(r + 1, c);
      line += top && bottom ? "█" : top ? "▀" : bottom ? "▄" : " ";
    }
    lines.push(line);
  }
  return lines.join("\n");
}

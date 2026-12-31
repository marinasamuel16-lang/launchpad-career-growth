// Turns a curriculum folder (manifest.json plus its files) into one package for Administration > Modules > Load a curriculum package.
//   node scripts/package-curriculum.mjs <curriculum folder> <output.json> [--after "text in title" ...]
// The package contains answer keys. Keep it out of this public repository.
import { readFileSync, writeFileSync } from "node:fs";
import { basename, extname, isAbsolute, join, normalize, relative, resolve } from "node:path";

const [folder, out, ...rest] = process.argv.slice(2);
if (!folder || !out)
  throw new Error(
    "Usage: node scripts/package-curriculum.mjs <folder> <output.json> [--after <text>]",
  );
const inRepo = relative(resolve(import.meta.dirname, ".."), resolve(out));
if (!inRepo.startsWith("..") && !isAbsolute(inRepo))
  throw new Error("Write the package outside the repository: it contains answer keys.");
const after = rest.filter((_, i) => rest[i - 1] === "--after").map((s) => s.toLowerCase());
const MIME = {
  ".pdf": "application/pdf",
  ".zip": "application/zip",
  ".csv": "text/csv",
  ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
};
const m = JSON.parse(readFileSync(join(folder, "manifest.json"), "utf8"));

const materials = m.materials.map((x) => {
  const path = normalize(x.file);
  // Both areas use the files in curriculum/shared, two folders up. Nothing marked for administrators is ever packaged.
  const inside = path.replace(/^\.\.\/\.\.\/shared\//, "");
  if (inside.startsWith("..") || isAbsolute(inside) || path.includes("admin-only"))
    throw new Error(`Refusing to package ${x.file}`);
  const bytes = readFileSync(join(folder, path)),
    ext = extname(path).toLowerCase();
  const text = ext === ".md";
  return {
    kind: x.kind,
    title: x.title,
    audience: x.audience,
    file_name: text ? null : basename(path),
    mime: text ? null : (MIME[ext] ?? "text/plain"),
    after_session: after.some((a) => x.title.toLowerCase().includes(a)),
    body_md: text ? bytes.toString("utf8") : null,
    content_base64: text ? null : bytes.toString("base64"),
  };
});
const assessments = m.assessments.map((a) => ({ ...a, instructions: a.instructions ?? "" }));
const pack = { slug: m.slug, version: m.version, notes: m.notes ?? "", materials, assessments };
writeFileSync(out, JSON.stringify(pack), { mode: 0o600 });
console.log(
  `${m.title} ${m.version}: ${materials.length} materials, ${assessments.length} assessments, ${(JSON.stringify(pack).length / 1e6).toFixed(1)} MB`,
);
console.log(
  "Held back until after the session:",
  materials
    .filter((x) => x.after_session)
    .map((x) => x.title)
    .join("; ") || "none",
);

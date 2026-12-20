import { existsSync, statSync } from 'node:fs'
import { fileURLToPath, pathToFileURL } from 'node:url'
import path from 'node:path'
const ROOT = process.env.HOMESKU_SRC ?? '/tmp/hs-src'
export async function resolve(specifier, context, next) {
  let spec = specifier
  if (spec.startsWith('src/')) spec = pathToFileURL(path.join(ROOT, spec)).href
  if ((spec.startsWith('.') || spec.startsWith('file:')) && context.parentURL) {
    const base = spec.startsWith('file:') ? fileURLToPath(spec) : path.resolve(path.dirname(fileURLToPath(context.parentURL)), spec)
    for (const cand of [base, base + '.ts', path.join(base, 'index.ts')]) {
      if (existsSync(cand) && statSync(cand).isFile()) return next(pathToFileURL(cand).href, context)
    }
  }
  return next(specifier, context)
}

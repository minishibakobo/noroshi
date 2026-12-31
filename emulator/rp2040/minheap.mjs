// The smallest Ruby heap, to 1 KB, with which a method still ends without failing.
import { execFileSync } from 'node:child_process';
const [image, method] = process.argv.slice(2);
const ok = (bytes) => {
  let out;
  try {
    out = execFileSync('timeout', ['60', 'node', new URL('harness.mjs', import.meta.url).pathname, 'one', image, `${method} ${bytes}`], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
  } catch { return false; }
  return /LOOP .*"(hello|HELLO)|EVAL .*"hello"/.test(out) && !/EXCEPTION|FAIL/.test(out);
};
let low = 16, high = 220;
while (high - low > 1) {
  const mid = (low + high) >> 1;
  if (ok(mid * 1024)) high = mid; else low = mid;
}
console.log(`${image.split('/').at(-2)} ${method}: min heap ${high} KB`);

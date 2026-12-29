// The page works without this: it adds the copy buttons, the light switch, and the raising of the temple.
const root = document.documentElement, still = matchMedia('(prefers-reduced-motion: reduce)').matches

const theme = document.getElementById('theme')
const said = () => { theme.lastElementChild.textContent = root.dataset.theme === 'dark' ? 'Light' : 'Dark' }
theme.hidden = false
said()
theme.onclick = () => {
  root.dataset.theme = root.dataset.theme === 'dark' ? 'light' : 'dark'
  try { localStorage.setItem('theme', root.dataset.theme) } catch {}
  said()
}

if (navigator.clipboard) for (const pre of document.querySelectorAll('pre')) {
  const box = document.createElement('div'), b = document.createElement('button')
  box.className = 'code'
  b.type = 'button'
  b.textContent = 'Copy'
  pre.replaceWith(box)
  box.append(pre, b)
  let back
  b.onclick = async () => {
    try { await navigator.clipboard.writeText(pre.textContent); b.textContent = 'Copied' } catch { b.textContent = 'Not copied: select it' }
    clearTimeout(back)
    back = setTimeout(() => { b.textContent = 'Copy' }, 1600)
  }
}

const raise = document.querySelector('.raise input'), stage = document.querySelector('.stage')
const show = (v) => { raise.value = v; stage.style.setProperty('--raised', `${v}%`); raise.style.setProperty('--raised', `${v}%`) }
let moving = 0
raise.oninput = () => { cancelAnimationFrame(moving); show(raise.value) }
// It is rebuilt before the eyes once, when it comes into view, and stays so.
if (!still) {
  const ready = Promise.all([...stage.querySelectorAll('img')].map((i) => i.complete || new Promise((r) => { i.onload = i.onerror = r })))
  const seen = new IntersectionObserver(async ([e]) => {
    if (!e.isIntersecting) return
    seen.disconnect()
    await ready
    if (raise.value !== '100') return
    const from = performance.now(), step = (now) => {
      const t = Math.min((now - from) / 1500, 1)
      show(100 * (1 - (1 - t) ** 3))
      if (t < 1) moving = requestAnimationFrame(step)
    }
    moving = requestAnimationFrame(step)
  }, { threshold: 0.45 })
  seen.observe(stage)
}

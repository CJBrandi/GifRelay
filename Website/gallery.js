const art = document.querySelector('.art')
const reactions = [
  ['cat', 'Cat wearing sunglasses', '#ffaecd'],
  ['frog', 'Grinning frog', '#95dfff'],
  ['ghost', 'Surprised ghost', '#bdabff'],
]
let current = 0
function show(step) {
  current = (current + step + reactions.length) % reactions.length
  reactions.forEach(([id], index) => {
    document.getElementById(id).style.display = index === current ? 'inline' : 'none'
  })
  art.style.setProperty('--bg', reactions[current][2])
  art.setAttribute('aria-label', reactions[current][1])
  document.querySelector('output').textContent = '0' + (current + 1) + ' / 03'
}
document.querySelectorAll('.controls button').forEach((button, index) => {
  button.onclick = () => show(index ? 1 : -1)
})
const pause = document.querySelector('#pause')
function setPaused(value) {
  art.classList.toggle('paused', value)
  pause.textContent = value ? '▶' : 'Ⅱ'
  pause.setAttribute('aria-label', value ? 'Play animation' : 'Pause animation')
}
pause.onclick = () => setPaused(!art.classList.contains('paused'))
setPaused(matchMedia('(prefers-reduced-motion: reduce)').matches)
show(0)

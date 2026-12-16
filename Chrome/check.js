const heading = document.querySelector('h1')
const hint = document.querySelector('#hint')
const detail = document.querySelector('small')
const retry = document.querySelector('button')
document.querySelector('footer span').textContent = chrome.runtime.getManifest().version

async function checkConnection() {
  retry.disabled = true
  heading.textContent = 'Checking connection…'
  hint.textContent = 'Waiting for the Mac app’s local bridge.'
  detail.textContent = ''
  let timer
  try {
    // A status lookup for an unused job checks the real native host without importing media.
    const result = await Promise.race([
      chrome.runtime.sendNativeMessage('app.inputindex.chrome', {action: 'status', job: crypto.randomUUID()}),
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(Error('The Mac bridge took too long to respond.')), 15000)
      })
    ])
    if (result?.ok !== true) throw Error(result?.error || 'Unexpected response from the Mac bridge.')
    heading.textContent = 'Connected'
    hint.textContent = 'Chrome can reach Input Index on this Mac. Right-click an image on a web page and choose “Save full size to Input Index” to collect your first reference.'
  } catch (error) {
    heading.textContent = 'Connection failed'
    hint.textContent = 'Open Input Index on your Mac. In Settings, choose “Connect Chrome extension”, then check again.'
    detail.textContent = error.message
  } finally {
    clearTimeout(timer)
    retry.disabled = false
  }
}
retry.addEventListener('click', checkConnection)
checkConnection()

// Optional integration test. Use Playwright's Chrome for Testing in a disposable Mac user folder.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {chromium} = require('playwright-core')

async function main() {
  const home = fs.realpathSync(process.argv[2])
  const build = fs.realpathSync(path.join(__dirname, '..', '.build'))
  assert(home.startsWith(build + '/kit-smoke.') && home.endsWith('/Example Mac'), 'Expected a test home')
  const profile = home + '/Library/Application Support/Google/Chrome'
  const folder = home + '/Library/Application Support/Input Index/Chrome'
  const host = profile + '/NativeMessagingHosts/app.inputindex.chrome.json'
  const id = fs.readFileSync(path.join(__dirname, '../extension-id.txt'), 'utf8').trim()
  const url = 'chrome-extension://' + id + '/check.html'
  assert.equal(fs.realpathSync(host), host)
  assert.equal(fs.realpathSync(folder), folder)
  assert(!fs.existsSync(profile + '/Default'), 'Start with a fresh browser profile')
  const context = await chromium.launchPersistentContext(profile, {
    channel: 'chromium', headless: true, chromiumSandbox: true,
    args: ['--disable-extensions-except=' + folder, '--load-extension=' + folder],
    env: {...process.env, HOME: home}
  })
  try {
    // Chrome may navigate the initial blank tab instead of creating a new page.
    let check
    for (let i = 0; i < 150 && !check; i++) {
      check = context.pages().find(p => p.url() === url)
      if (!check) await new Promise(resolve => setTimeout(resolve, 100))
    }
    assert(check, 'Connection check did not open on first install')
    const title = check.locator('h1')
    async function expectHeading(text) {
      try {
        await check.getByRole('heading', {name: text, exact: true}).waitFor({timeout: 20000})
      } catch (error) {
        console.error(await check.locator('body').innerText())
        throw error
      }
      console.log(await title.innerText())
    }
    await expectHeading('Connected')
    const proof = process.env.INPUT_INDEX_PROOF_DIR || path.dirname(home)
    for (const width of [1440, 390]) {
      await check.setViewportSize({width, height: 844})
      assert(await check.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
      await check.screenshot({path: path.join(proof, 'connected-' + width + '.png')})
    }
    fs.renameSync(host, host + '.off')
    try {
      await check.getByRole('button', {name: 'Check again'}).click()
      await expectHeading('Connection failed')
    } finally {
      fs.renameSync(host + '.off', host)
    }
    await check.getByRole('button', {name: 'Check again'}).click()
    await expectHeading('Connected')
    assert(!fs.existsSync(home + '/Library/Application Support/Input Index/Inbox3'))
    console.log('Chrome for Testing ' + context.browser().version() + ' reached the installed Mac bridge')
  } finally {
    console.log(context.pages().map(p => p.url()))
    await context.close()
  }
}
main().catch(e => {console.error(e); process.exitCode = 1})

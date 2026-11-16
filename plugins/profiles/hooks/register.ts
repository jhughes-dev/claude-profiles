import type { Register } from 'claude-code'

// Startup nudge: toast why, and offer the fitting command as the Tab suggestion.
export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const started = await next(e)
    if (!e.isInteractive) return started

    // Not awaited: the status check may fetch, and must not hold up startup.
    void $.process
      .run(['bash', `${$.plugin.root}/scripts/suggest-command.sh`, e.cwd], { timeoutMs: 20000 })
      .then(ran => {
        const [command = '', reason = ''] = ran.stdout.trim().split('\t')
        if (ran.exitCode !== 0 || !command.startsWith('/profiles:')) return
        if (reason !== '') $.ui.toast(`${reason} Tab for ${command}`, { timeoutMs: 8000 })
        return $.prompt.suggest({ text: command })
      })
      .catch(() => undefined)

    return started
  })
}

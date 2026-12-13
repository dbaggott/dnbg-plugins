import type { EngineInterface, Register } from 'claude-code'

import { onModelSwitch, registerBand, showSaved, startBand } from './band'
import { registerLater, startLater } from './later'
import { readOptions } from './options'
import { checkSavedModel, startSavedModel } from './saved-model'
import { registerTranscripts } from './transcripts'

// How long after a model switch to look at the settings file again, in case
// the saved model is written after the switch is reported.
const SETTLE_MS = 500

/** Announces a newly saved non-standard model; whether there was one. */
async function announceSaved($: EngineInterface, standard: string): Promise<boolean> {
  const saved = await checkSavedModel($, standard)
  if (saved !== null) await showSaved($, saved, standard)
  return saved !== null
}

export const register: Register = on => {
  // The standard model, once session start has read the options; without them
  // there is no band and nothing to announce.
  let standard: string | null = null

  // One hook per event for the module: the engine takes no second.
  on('session.start', async ($, e, next) => {
    const started = await next(e)
    await startLater($)
    await startSavedModel($)
    try {
      standard = (await readOptions($)).standard_model
    } catch (error) {
      $.ui.log(`dnbg options could not be read, so the usage band is off: ${String(error)}`)
    }
    // Headless runs draw no band.
    if (e.isInteractive && standard !== null) await startBand($, standard)

    return started
  })

  on('classic.PostModelSwitch', async ($, e, next) => {
    const result = await next(e)
    if (standard === null) return result
    await onModelSwitch($, e.cache_ttl, standard)
    if (!(await announceSaved($, standard))) {
      await $.clock.sleep(SETTLE_MS)
      await announceSaved($, standard)
    }

    return result
  })

  // A save of the default model writes user settings. Whether Claude Code
  // reports its own /model write here is unverified, so the re-check after a
  // switch stays; this catches a save that lands later than that.
  on('classic.ConfigChange', async ($, e, next) => {
    const result = await next(e)
    if (e.source === 'user_settings' && standard !== null) await announceSaved($, standard)

    return result
  })

  registerLater(on)
  registerBand(on, () => standard)
  registerTranscripts(on)
}

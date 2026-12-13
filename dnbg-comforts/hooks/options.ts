import type { EngineInterface } from 'claude-code'

/**
 * The options in force, from `scripts/options.sh`: this plugin's copy of
 * dnbg-workflow's loader, which owns every source and default, so none is
 * decided here.
 */
export type Options = { standard_model: string; data_dir: string }

export async function readOptions($: EngineInterface): Promise<Options> {
  const ran = await $.process.run([`${$.plugin.root}/scripts/options.sh`, '--json'])
  if (ran.exitCode !== 0) throw new Error(`options.sh --json failed: ${ran.stderr.trim()}`)
  return JSON.parse(ran.stdout) as Options
}

export async function home($: EngineInterface): Promise<string> {
  const value = await $.env.get('HOME')
  if (!value) throw new Error('HOME is not set')
  return value
}

/** The data directory, `~` expanded. */
export async function dataDir($: EngineInterface): Promise<string> {
  const { data_dir } = await readOptions($)
  return data_dir.startsWith('~/') ? `${await home($)}${data_dir.slice(1)}` : data_dir
}

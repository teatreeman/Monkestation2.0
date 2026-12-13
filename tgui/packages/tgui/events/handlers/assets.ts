import { loadMappings } from 'common/assets';
import { fetchRetry } from 'tgui-core/http';
import { loadedMappings } from '../../assets';
import { gameDataAtom, store } from '../store';

// --------- Handlers -------------------------------------------------------///

export function handleLoadAssets(payload: Record<string, string>): void {
  loadMappings(payload, loadedMappings);

  if (
    'icon_ref_map.json' in payload &&
    Byond.iconRefMap &&
    Object.keys(Byond.iconRefMap).length === 0
  ) {
    fetchRetry(payload['icon_ref_map.json'])
      .then((res) => res.json())
      .then(setIconRefMap)
      .catch(console.error);
  }
}

// --------- Helpers --------------------------------------------------------///

// https://biomejs.dev/linter/rules/no-assign-in-expressions/
function setIconRefMap(map: Record<string, string>): void {
  Byond.iconRefMap = map;
  // DmIcon looks its icon up in the map when it renders. A window's first UI usually renders before the map has
  // arrived, so render it again now: a UI without autoupdate (e.g. the smartfridge) would otherwise show no icons
  // until its data changes.
  store.set(gameDataAtom, (prev) => ({ ...prev }));
}

import type { ExternalPlayerId } from '../types';

export const EXTERNAL_PLAYER_OPTIONS: Array<{ id: ExternalPlayerId; label: string }> = [
  { id: 'auto', label: 'Auto (Android Chooser / Desktop .m3u)' },
  { id: 'm3u', label: 'Default App (.m3u Playlist)' },
  { id: 'vlc', label: 'VLC (vlc://)' },
  { id: 'mpv-handler', label: 'mpv (mpv-handler://)' },
  { id: 'iina', label: 'IINA (macOS)' },
  { id: 'potplayer', label: 'PotPlayer (Windows)' },
];

export function ExternalPlayerSelect({
  value,
  onChange,
  className,
}: {
  value: ExternalPlayerId;
  onChange: (next: ExternalPlayerId) => void;
  className?: string;
}) {
  return (
    <select
      aria-label="External player"
      value={value}
      onChange={(e) => onChange(e.target.value as ExternalPlayerId)}
      className={
        className ||
        'w-full h-11 rounded-xl bg-[#131418] border border-[#252730] px-3.5 text-base sm:text-sm font-semibold text-white cursor-pointer'
      }
    >
      {EXTERNAL_PLAYER_OPTIONS.map((opt) => (
        <option key={opt.id} value={opt.id}>
          {opt.label}
        </option>
      ))}
    </select>
  );
}

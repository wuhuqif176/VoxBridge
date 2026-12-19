export interface AudioNrModule {
  nrIsSupported(): boolean;
  nrStart(): boolean;
  nrStop(): void;
  nrProcess(chunk: ArrayBuffer): ArrayBuffer;
  nrSetBypass(bypass: boolean): void;
  nrSetStrength(tier: number): void;
  nrGetLastError(): string;
}

export const nrIsSupported: () => boolean;
export const nrStart: () => boolean;
export const nrStop: () => void;
export const nrProcess: (chunk: ArrayBuffer) => ArrayBuffer;
export const nrSetBypass: (bypass: boolean) => void;
export const nrSetStrength: (tier: number) => void;
export const nrGetLastError: () => string;

declare const audioNr: AudioNrModule;
export default audioNr;

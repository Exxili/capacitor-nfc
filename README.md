# Capacitor NFC Plugin (@exxili/capacitor-nfc)

A Capacitor plugin for reading and writing NFC tags on iOS and Android devices. This plugin allows you to:

- Read NDEF messages from NFC tags.
- Write NDEF messages to NFC tags.
- Check whether NFC is enabled, disabled, or unsupported.
- Use Android reader mode to read another phone that emulates an NDEF tag through host card emulation (HCE).

**Note**: NFC functionality is only available on compatible iOS devices running iOS 13.0 or later.

This project is maintained on a best-effort basis. No response, review, or release timeframe is guaranteed

## Table of Contents

- [Capacitor NFC Plugin (@exxili/capacitor-nfc)](#capacitor-nfc-plugin-exxilicapacitor-nfc)
  - [Table of Contents](#table-of-contents)
  - [Installation](#installation)
  - [iOS Setup](#ios-setup)
    - [1. Enable NFC Capability](#1-enable-nfc-capability)
    - [2. Add Usage Description](#2-add-usage-description)
  - [Android Setup](#android-setup)
    - [Reader mode (reading phones that emulate a card)](#reader-mode-reading-phones-that-emulate-a-card)
  - [Usage](#usage)
    - [Reading NFC Tags](#reading-nfc-tags)
    - [Writing NFC Tags](#writing-nfc-tags)
  - [API](#api)
    - [Methods](#methods)
      - [`isSupported()`](#issupported)
      - [`getStatus()`](#getstatus)
      - [`startScan()`](#startscan)
      - [`cancelScan()`](#cancelscan)
      - [`writeNDEF(options: NDEFWriteOptions<T extends string | number[] | Uint8Array = string>)`](#writendefoptions-ndefwriteoptionst-extends-string--number--uint8array--string)
      - [`cancelWriteAndroid()`](#cancelwriteandroid)
      - [`setReaderMode(options: ReaderModeOptions)`](#setreadermodeoptions-readermodeoptions)
    - [Listeners](#listeners)
      - [`onRead(listener: (data: NDEFMessagesTransformable) => void)`](#onreadlistener-data-ndefmessagestransformable--void)
    - [Interfaces](#interfaces)
      - [`NDEFWriteOptions`](#ndefwriteoptions)
      - [`ReaderModeOptions`](#readermodeoptions)
      - [`NDEFMessagesTransformable`](#ndefmessagestransformable)
      - [`NDEFMessages`](#ndefmessages)
      - [`NDEFMessage`](#ndefmessage)
      - [`NDEFRecord`](#ndefrecord)
      - [`NFCError`](#nfcerror)
  - [Integration into a Capacitor App](#integration-into-a-capacitor-app)
  - [Example](#example)
  - [License](#license)

## Installation

Install the plugin using npm:

```bash
npm install @exxili/capacitor-nfc
npx cap sync
```

## iOS Setup

To use NFC functionality on iOS, you need to perform some additional setup steps.

### 1. Enable NFC Capability

In Xcode:

1. Open your project (`.xcworkspace` file) in Xcode.
2. Select your project in the Project Navigator.
3. Select your app target.
4. Go to the **Signing & Capabilities** tab.
5. Click the `+ Capability` button.
6. Add **Near Field Communication Tag Reading**.

> **Advanced tag formats:** If you need ISO 7816, ISO 15693, or FeliCa access (to read raw UIDs, system codes, etc.), Apple requires additional entitlements in your provisioning profile and `Info.plist`. The plugin will fall back automatically when they are absent, but to unlock the full feature set add the relevant keys:
>
> ```xml
> <key>com.apple.developer.nfc.readersession.felica.systemcodes</key>
> <array>
>   <string>12FC</string>
>   <string>0000</string>
> </array>
> <key>com.apple.developer.nfc.readersession.iso7816.select-identifiers</key>
> <array>
>   <string>D2760000850100</string>
>   <string>D2760000850101</string>
>   <string>D2760001180101</string>
>   <string>00000000000000</string>
> </array>
> ```
>
> Replace the sample identifiers with the values required for your tags. Consult Apple's CoreNFC documentation for the complete list of entitlement keys.
>
> For NFC Forum Type 4 tags, include the NDEF application identifier `D2760000850101` in `com.apple.developer.nfc.readersession.iso7816.select-identifiers`. In `full` and `compat` modes, the plugin reads NDEF records from ISO 7816 tags. If a tag is blank or lacks NDEF support, the scan still returns its UID in `tagInfo` and an `ID` record.

### 2. Add Usage Description

Add the `NFCReaderUsageDescription` key to your `Info.plist` file to explain why your app needs access to NFC.

In your `Info.plist` file (usually located at `ios/App/App/Info.plist`), add:

```xml
<key>NFCReaderUsageDescription</key>
<string>This app requires access to NFC to read and write NFC tags.</string>
```

Replace the description with a message that explains why your app needs NFC access.

## Android Setup

Add the following to your `AndroidManifest.xml` file:

```xml
<uses-permission android:name="android.permission.NFC" />
<uses-feature android:name="android.hardware.nfc" android:required="true" />
```

### Reader mode (reading phones that emulate a card)

By default, the plugin uses Android's foreground dispatch. When two phones are close together, either phone can become the reader. Enable reader mode on the phone that should read the other phone's emulated card.

Both modes use the same `nfcTag`, `nfcError` and `nfcWriteSuccess` events. If the other phone has stopped emulating a tag, you may receive an `ID` record with a random identifier. Check for the NDEF record you expect.

To enable reader mode at startup, add the following setting to your Capacitor config.

```typescript
// capacitor.config.ts
const config: CapacitorConfig = {
  plugins: {
    NFC: {
      readerMode: true,
    },
  },
};
```

You can also switch modes at runtime with [`setReaderMode`](#setreadermodeoptions-readermodeoptions).

```typescript
await NFC.setReaderMode({ enabled: true });
```

While reader mode is active in the foreground, this phone cannot act as a card for HCE or wallet payments. NFC taps also stop launching other apps. Normal behavior returns when the app pauses or you disable reader mode.

## Usage

Import the plugin into your code:

```typescript
import { NFC } from '@exxili/capacitor-nfc';
```

### Reading NFC Tags

To read NFC tags, you need to listen for `nfcTag` events. On iOS, you must also start the NFC scanning session using `startScan()`.

```typescript
import { NFC, NDEFMessagesTransformable, NFCError } from '@exxili/capacitor-nfc';

// Start NFC scanning (iOS only)
NFC.startScan().catch((error) => {
  console.error('Error starting NFC scan:', error);
});

// Listen for NFC tag detection
NFC.onRead((data: NDEFMessagesTransformable) => {
  // Text (T) and URI (U) records decoded; others best-effort UTF-8
  const asString = data.string();
  console.log('First record text payload:', asString.messages[0]?.records[0]?.payload);

  // Raw bytes
  const asUint8 = data.uint8Array();
  console.log('First record raw bytes length:', asUint8.messages[0]?.records[0]?.payload.length);

  // Access tag information (UID, tech types, etc.)
  const info = asString.tagInfo;
  if (info?.fallback) {
    console.log('Reader fallback mode:', info.fallbackMode, 'Reason:', info.reason);
  } else if (info) {
    console.log('Tag UID:', info.uid);
    console.log('Tag technologies:', info.techTypes);
    console.log('Tag type:', info.type);
    if (info.maxSize) {
      console.log('Max NDEF size:', info.maxSize);
    }
    console.log('Is writable:', info.isWritable);
  }
});

// Handle NFC errors
NFC.onError((error: NFCError) => {
  console.error('NFC Error:', error);
});
```

### Writing NFC Tags

To write NDEF messages to NFC tags, use the `writeNDEF` method and listen for `onWrite` events.

```typescript
import { NFC, NDEFWriteOptions, NFCError } from '@exxili/capacitor-nfc';

const message: NDEFWriteOptions = {
  records: [
    {
      type: 'T', // Well Known Text record. String payload will be encoded as: [status][lang='en'][UTF-8 text]
      payload: 'Hello, NFC!',
    },
    {
      type: 'U', // Well Known URI record. String payload encoded as: [0x00][URI bytes]
      payload: 'https://example.com',
    },
    {
      type: 'T',
      payload: new Uint8Array([0x01, 0x65, 0x48, 0x69]), // Raw bytes preserved (DO NOT re-format)
    },
  ],
};

// For complete control over binary content, use raw mode:
const rawMessage: NDEFWriteOptions = {
  rawMode: true, // Bypasses automatic Text/URI formatting
  records: [
    {
      type: 'T',
      payload: 'Hello, NFC!', // Written as UTF-8 bytes without Text record prefix
    },
    {
      type: 'custom',
      payload: new Uint8Array([0x01, 0x02, 0x03, 0x04]), // Exact bytes written to tag
    },
  ],
};

// Write NDEF message to NFC tag
NFC.writeNDEF(message)
  .then(() => {
    console.log('Write initiated');
  })
  .catch((error) => {
    console.error('Error writing to NFC tag:', error);
  });

// Listen for write success
NFC.onWrite(() => {
  console.log('NDEF message written successfully.');
});

// Handle NFC errors
NFC.onError((error: NFCError) => {
  console.error('NFC Error:', error);
});
```

## API

### Methods

#### `isSupported()`

Returns if NFC is supported on the scanning device.

**Returns**: `Promise<{ supported: boolean }>`

#### `getStatus()`

Available since **0.0.14**. Returns the current NFC status without starting a scan or changing device settings. Use this when your UI needs to distinguish between unsupported NFC and NFC that needs to be enabled on Android.

**Returns**: `Promise<{ status: NfcStatus }>`

`NfcStatus` is an exported type with these values:

| Status | Meaning |
| --- | --- |
| `ENABLED` | NFC is supported and enabled on Android, or NFC tag reading is available on iOS. |
| `DISABLED` | NFC is supported but currently switched off. Android only. |
| `NOT_SUPPORTED` | NFC is unavailable on the device. Always returned on web. |

iOS returns either `ENABLED` or `NOT_SUPPORTED`. The result is a snapshot; call `getStatus()` again after the user returns from device settings to refresh your UI.

```typescript
import { NFC } from '@exxili/capacitor-nfc';

const { status } = await NFC.getStatus();

switch (status) {
  case 'ENABLED':
    console.log('NFC is available');
    break;
  case 'DISABLED':
    console.log('Please enable NFC in your device settings');
    break;
  case 'NOT_SUPPORTED':
    console.log('NFC is not supported on this device');
    break;
}
```

#### `startScan()`

Starts the NFC scanning session on **_iOS only_**. Android devices are always in reading mode, so setting up the `nfcTag` listener is sufficient to handle tag reads on Android.

The iOS implementation now adapts automatically if the extended CoreNFC entitlements (ISO 7816, ISO 15693, FeliCa) are missing. The plugin first attempts the advanced tag reader so you can access UID/tech info. When iOS reports `Missing required entitlement`, the plugin downgrades to a compatibility mode (ISO 14443 and ISO 15693, without FeliCa) and, if necessary, to the classic NDEF reader. A synthetic `nfcTag` event is emitted with `tagInfo.fallback`, `tagInfo.fallbackMode`, and `tagInfo.reason` so your UI can react immediately.

You can override the mode explicitly:

- `mode: 'auto'` (default) – advanced reader with automatic downgrade and caching.
- `mode: 'full'` – force a fresh attempt at the advanced reader, resetting cached fallback state.
- `mode: 'compat'` – skip the advanced probe and jump straight to the compatibility reader (ISO 14443 and ISO 15693, without FeliCa).
- `mode: 'ndef'` – bypass tag sessions entirely and revert to the legacy NDEF-only reader.

Legacy booleans `forceFull`, `forceCompat`, and `forceNDEF` map to the options above for backwards compatibility.

If the user taps **Cancel** on the iOS scan sheet, `NFC.onError` receives an `nfcError` event with the system's localized message. You can use this event to stop your loading indicator. A completed scan, a call to `cancelScan()`, or a new `startScan()` replacing a scan won't trigger a cancellation event.

**Returns**: `Promise<void>`

```typescript
NFC.startScan({ mode: 'auto' })
  .then(() => {
    // Scanning started
  })
  .catch((error) => {
    console.error('Error starting NFC scan:', error);
  });
```

On iOS you can replace the texts shown below the system title of the scan sheet, for example to localize them. Each text is optional; a missing or empty text keeps the English default. Android ignores this option.

```typescript
NFC.startScan({
  messages: {
    prompt: 'Halten Sie Ihr iPhone an den NFC-Tag.', // while waiting for a tag
    success: 'Tag gelesen.', // after a tag was read
    multipleTags: 'Mehrere Tags erkannt. Bitte nur einen Tag verwenden.', // more than one tag in the field
    readError: 'Tag konnte nicht gelesen werden.', // tag detected but not readable
  },
});
```

#### `cancelScan()`

Immediately invalidates the active iOS CoreNFC reader session (if any). Useful when you want to abort a scan early instead of waiting for the user to cancel or for a tag detection timeout.

Platform notes:

- On iOS, this ends the scan without emitting `nfcError`. You can call `startScan()` again once the promise resolves.
- On Android, the app keeps listening via foreground dispatch or reader mode. Ignore subsequent events or update your UI as needed.

```typescript
await NFC.cancelScan(); // iOS: ends session; Android: no-op
// Optionally restart
await NFC.startScan();
```

**Returns**: `Promise<void>`

#### `writeNDEF(options: NDEFWriteOptions<T extends string | number[] | Uint8Array = string>)`

Writes an NDEF message to an NFC tag.

Payload may be provided as a string, `Uint8Array`, or an array of numbers.

Automatic formatting rules (to aid interoperability):

- Text (`type: 'T'` + string payload): encoded per NFC Forum RTD Text spec `[status][lang=en][UTF-8 text]`.
- URI (`type: 'U'` + string payload): encoded as `[0x00][UTF-8 URI bytes]` (prefix compression not yet applied).
- Any other `type` + string payload: UTF-8 bytes only (no extra framing).
- `Uint8Array` or `number[]` payloads are treated as raw bytes and written verbatim (never altered).

**Raw Mode**: Set `rawMode: true` to bypass automatic Well Known Type formatting entirely. All string payloads will be written as UTF-8 bytes without Text ('T') or URI ('U') prefixes, giving you complete control over the binary content.

If you need full manual control of a Text or URI record, supply raw bytes (number[] / Uint8Array) and the plugin will not modify them.

If you attempt to write zero records the promise rejects with `Error("At least one NDEF record is required")`.

Android use: since Android has no default UI for reading and writing NFC tags, it is recommended that you add a UI indicator to your application when calling `writeNDEF` and remove it in the `nfcWriteSuccess` listener callback and the `nfcError` listener callback. This will prevent accidental writes to tags that your users intended to read from.

**Parameters**:

- `options: NDEFWriteOptions<T extends string | number[] | Uint8Array = string>` - The NDEF message to write. Must include at least one record.

**Returns**: `Promise<void>`

```typescript
NFC.writeNDEF(options)
  .then(() => {
    // Write initiated
  })
  .catch((error) => {
    console.error('Error writing NDEF message:', error);
  });
```

#### `cancelWriteAndroid()`

Cancels an Android NFC write operation. Android does not have a native UI for NFC tag writing, so this method allows developers to hook up a custom UI to cancel an in-progress scan.

#### `setReaderMode(options: ReaderModeOptions)`

Available since **0.0.15**. Switches Android tag detection between foreground dispatch (`enabled: false`, the default) and [reader mode](#reader-mode-reading-phones-that-emulate-a-card) (`enabled: true`).

The change applies immediately if the app is in the foreground, and on the next resume otherwise. The value overrides `plugins.NFC.readerMode` for the lifetime of the plugin instance.

Platform notes:

- Android: switches the detection mode.
- iOS: resolves without changing the scan session.
- Web: rejects with `NFC is not supported on web`.

**Parameters**:

- `options: ReaderModeOptions` - `{ enabled: boolean }`.

**Returns**: `Promise<void>`

```typescript
await NFC.setReaderMode({ enabled: true });
```

### Listeners

#### `onRead(listener: (data: NDEFMessagesTransformable) => void)`

Adds a listener for NFC tag detection events. Returns type `NDEFMessagesTransformable`, which returns the following methods to provide the payload:

- `string()`: Returns `NDEFMessages<string>`, where all payloads are strings.
- `base64()`: Returns `NDEFMessages<string>`, where all payloads are the base64-encoded payloads read from the NFC tag.
- `uint8Array()`: Returns `NDEFMessages<Uint8Array>`, where all payloads are the `Uint8Array` bytes from the NFC tag.
- `numberArray()`: Returns `NDEFMessages<number[]>`, where all payloads' bytes from the NFC tag are represented as a `number[]`.

**Parameters**:

- `listener: (data: NDEFMessagesTransformable) => void` - The function to call when an NFC tag is detected.

**Returns**: `() => void` Unsubscribe function to remove just this listener.

```typescript
const offRead = NFC.onRead((data) => {
  const textRecords = data.string(); // Decoded string representation
  const base64Records = data.base64(); // Original base64 payloads
  const bytesRecords = data.uint8Array(); // Uint8Array payloads
  const numArrayRecords = data.numberArray(); // number[] representation
  console.log(textRecords);
});

// Later (component unmount / cleanup)
offRead();
```

> Tip: Register listeners once per screen/component and always dispose them when unmounting to avoid duplicate callbacks.

````

#### On Error

Adds a listener for NFC error events.

**Parameters**:

- `listener: (error: NFCError) => void` - The function to call when an NFC error occurs.

**Returns**: `() => void` Unsubscribe function.

#### On Error

Adds a listener for NFC error events.

**Parameters**:

- `listener: (error: NFCError) => void` - The function to call when an NFC error occurs.

**Returns**: `() => void` Unsubscribe function.

```typescript
const offError = NFC.onError(err => console.error('NFC Error:', err));
// later
offError();
````

### Interfaces

#### `NDEFWriteOptions`

Options for writing an NDEF message.

```typescript
interface NDEFWriteOptions<T extends string | number[] | Uint8Array = string> {
  records: NDEFRecord<T>[];
  /**
   * When true, bypasses automatic Well Known Type formatting (Text 'T' and URI 'U' prefixes).
   * All payloads are written as raw bytes without additional framing.
   */
  rawMode?: boolean;
}
```

#### `NDEFMessagesTransformable`

Returned by `onRead` and includes the following methods to provide the payload:

- `string()`: Returns `NDEFMessages<string>`, where all payloads are strings.
- `base64()`: Returns `NDEFMessages<string>`, where all payloads are the base64-encoded payloads read from the NFC tag.
- `uint8Array()`: Returns `NDEFMessages<Uint8Array>`, where all payloads are the `Uint8Array` bytes from the NFC tag.
- `numberArray()`: Returns `NDEFMessages<number[]>`, where all payloads bytes from the NFC tag represented as a `number[]`.

```typescript
interface NDEFMessagesTransformable {
  base64: () => NDEFMessages<string>; // Original base64 strings
  uint8Array: () => NDEFMessages<Uint8Array>; // Raw bytes
  string: () => NDEFMessages<string>; // Decoded (T & U handled, others UTF-8 best-effort)
  numberArray: () => NDEFMessages<number[]>; // Raw bytes as number[]
}
```

#### `NDEFMessages`

Data received from an NFC tag.

```typescript
interface NDEFMessages {
  messages: NDEFMessage[];
  tagInfo?: TagInfo;
}
```

#### `TagInfo`

Information about the NFC tag that was read.

```typescript
interface TagInfo {
  /**
   * The unique identifier of the tag (UID) as a hex string
   */
  uid?: string;

  /**
   * The NFC tag technology types supported
   */
  techTypes?: string[];

  /**
   * The maximum size of NDEF message that can be written to this tag (if applicable)
   */
  maxSize?: number;

  /**
   * Whether the tag is writable
   */
  isWritable?: boolean;

  /**
   * The tag type (e.g., "ISO14443-4", "MifareClassic", etc.)
   */
  type?: string;

  /**
   * Present when the plugin downgraded capabilities for compatibility.
   */
  fallback?: boolean;

  /**
   * Which fallback strategy is in use (`compat` or `ndef`).
   */
  fallbackMode?: 'compat' | 'ndef';

  /**
   * Reason metadata (e.g., `missing-entitlement`).
   */
  reason?: string;
}
```

#### `StartScanOptions`

Optional tweaks for the iOS reader behavior.

```typescript
interface StartScanOptions {
  mode?: 'auto' | 'full' | 'compat' | 'ndef';
  forceFull?: boolean;
  forceCompat?: boolean;
  forceNDEF?: boolean;
  /**
   * iOS only: texts shown below the system title of the scan sheet. A missing text keeps the English default.
   */
  messages?: ScanSheetMessages;
}

interface ScanSheetMessages {
  prompt?: string; // shown while the sheet waits for a tag
  success?: string; // shown after a tag was read
  multipleTags?: string; // shown while more than one tag is in the field
  readError?: string; // shown when a tag was detected but could not be read
}
```

#### `ReaderModeOptions`

Options for `setReaderMode` (Android).

```typescript
interface ReaderModeOptions {
  enabled: boolean;
}
```

#### `NDEFMessage`

An NDEF message consisting of one or more records.

```typescript
interface NDEFMessage {
  records: NDEFRecord[];
}
```

#### `NDEFRecord`

An NDEF record. `payload` is, by default, an array of bytes representing the data; this is how an `NDEFRecord` is read from an NFC tag. You can choose to provide an `NDEFRecord` as a string a `Uint8Array` also.

```typescript
interface NDEFRecord<T = number[]> {
  /**
   * The type of the record.
   */
  type: string;

  /**
   * The payload of the record.
   */
  payload: T;
}
```

#### `NFCError`

An NFC error.

```typescript
interface NFCError {
  /**
   * The error message.
   */
  error: string;
}
```

## Integration into a Capacitor App

To integrate this plugin into your Capacitor app:

1. **Install the plugin:**

   ```bash
   npm install @exxili/capacitor-nfc
   npx cap sync
   ```

2. **Import the plugin in your code:**

   ```typescript
   import { NFC } from '@exxili/capacitor-nfc';
   ```

3. **Use the plugin methods as described in the [Usage](#usage) section.**

## Example

Here's a complete example of how to read and write NFC tags in your app:

```typescript
import { NFC, NDEFWriteOptions, NFCError, NDEFMessagesTransformable } from '@exxili/capacitor-nfc';

// Check if NFC is supported (optional gating logic)
const { supported } = await NFC.isSupported();
if (!supported) {
  console.warn('NFC not supported on this device');
}

// Start NFC scanning (needed on iOS only)
NFC.startScan().catch((err) => console.error('Failed to start scan', err));

// Read listener returns a transformable wrapper
const offRead = NFC.onRead((data: NDEFMessagesTransformable) => {
  const textView = data.string(); // NDEFMessages<string>
  const rawBytesView = data.uint8Array(); // NDEFMessages<Uint8Array>

  const firstText = textView.messages[0]?.records[0]?.payload;
  const firstLength = rawBytesView.messages[0]?.records[0]?.payload.length;
  console.log('First text record:', firstText);
  console.log('First record byte length:', firstLength);
});

// Error listener (covers read & write errors)
const offError = NFC.onError((error: NFCError) => console.error('NFC Error:', error));

// Prepare an NDEF message to write (auto-formats Text/URI if payload is string)
const message: NDEFWriteOptions = {
  records: [
    { type: 'T', payload: 'Hello, NFC!' },
    { type: 'U', payload: 'https://example.com' },
  ],
};

await NFC.writeNDEF(message).catch((err) => console.error('Write failed', err));

const offWrite = NFC.onWrite(() => console.log('Write success'));

// Later (cleanup)
offRead();
offError();
offWrite();
```

## License

[MIT License](https://opensource.org/license/mit)

---

**Support**: If you encounter any issues or have questions, feel free to open an issue.

---

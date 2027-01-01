package com.gokseluyulmaz.flutternfc;

import android.nfc.NdefMessage;
import android.nfc.NdefRecord;
import android.nfc.Tag;
import android.nfc.tech.IsoDep;
import android.nfc.tech.MifareClassic;
import android.nfc.tech.MifareUltralight;
import android.nfc.tech.Ndef;
import android.nfc.tech.NfcA;
import android.nfc.tech.NfcB;
import android.nfc.tech.NfcF;
import android.nfc.tech.NfcV;
import android.nfc.tech.TagTechnology;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Collects what a card tells anyone, without keys. Dart code decodes it. */
final class CardInfo {

    private static final byte[] NTAG_GET_VERSION = {0x60};
    private static final byte[] NFC_V_GET_SYSTEM_INFO = {0x02, 0x2B};

    private CardInfo() {
    }

    static Map<String, Object> read(TagTechnology card) throws IOException {
        Tag tag = card.getTag();
        Map<String, Object> info = new HashMap<>();
        info.put("uid", Hex.encode(tag.getId()));
        List<String> techs = new ArrayList<>();
        for (String tech : tag.getTechList()) {
            techs.add(tech.substring(tech.lastIndexOf('.') + 1));
        }
        info.put("techs", techs);

        NfcA nfcA = NfcA.get(tag);
        if (nfcA != null) {
            info.put("atqa", Hex.encode(nfcA.getAtqa()));
            info.put("sak", (int) nfcA.getSak());
        }
        NfcB nfcB = NfcB.get(tag);
        if (nfcB != null) {
            putHex(info, "applicationData", nfcB.getApplicationData());
            putHex(info, "protocolInfo", nfcB.getProtocolInfo());
        }
        NfcF nfcF = NfcF.get(tag);
        if (nfcF != null) {
            putHex(info, "systemCode", nfcF.getSystemCode());
            putHex(info, "manufacturer", nfcF.getManufacturer());
        }
        IsoDep isoDep = IsoDep.get(tag);
        if (isoDep != null) {
            putHex(info, "historicalBytes", isoDep.getHistoricalBytes());
        }
        MifareClassic classic = MifareClassic.get(tag);
        if (classic != null) {
            info.put("classicSize", classic.getSize());
            info.put("classicSectors", classic.getSectorCount());
            info.put("classicBlocks", classic.getBlockCount());
        }
        MifareUltralight ultralight = MifareUltralight.get(tag);
        if (ultralight != null) {
            info.put("ultralightC", ultralight.getType() == MifareUltralight.TYPE_ULTRALIGHT_C);
        }
        putNdef(info, Ndef.get(tag));

        // SAK 0 is a plain type 2 tag, where Ultralight EV1 and NTAG answer this.
        if (card instanceof NfcA && nfcA.getSak() == 0) {
            putHex(info, "version", ask(card, () -> ((NfcA) card).transceive(NTAG_GET_VERSION)));
        } else if (card instanceof NfcV) {
            putHex(info, "systemInfo", ask(card, () -> ((NfcV) card).transceive(NFC_V_GET_SYSTEM_INFO)));
        }
        return info;
    }

    private interface Question {
        byte[] ask() throws IOException;
    }

    /** Returns null if the card does not know the command, and wakes it up again. */
    private static byte[] ask(TagTechnology card, Question question) throws IOException {
        try {
            return question.ask();
        } catch (IOException e) {
            card.close();
            card.connect();
            return null;
        }
    }

    private static void putNdef(Map<String, Object> info, Ndef ndef) {
        if (ndef == null) {
            return;
        }
        info.put("ndefSize", ndef.getMaxSize());
        info.put("ndefWritable", ndef.isWritable());
        List<String> records = new ArrayList<>();
        NdefMessage message = ndef.getCachedNdefMessage();
        if (message != null) {
            for (NdefRecord record : message.getRecords()) {
                records.add(describe(record));
            }
        }
        info.put("ndefRecords", records);
    }

    private static String describe(NdefRecord record) {
        byte[] payload = record.getPayload();
        if (record.getTnf() == NdefRecord.TNF_WELL_KNOWN
                && Arrays.equals(record.getType(), NdefRecord.RTD_TEXT) && payload.length > 0) {
            int start = 1 + (payload[0] & 0x3F);
            if (start <= payload.length) {
                String charset = (payload[0] & 0x80) == 0 ? "UTF-8" : "UTF-16";
                return new String(payload, start, payload.length - start,
                        java.nio.charset.Charset.forName(charset));
            }
        }
        if (record.toUri() != null) {
            return record.toUri().toString();
        }
        // Only the type: a payload can hold secrets such as a Wi-Fi password.
        String mimeType = record.toMimeType();
        return (mimeType == null ? "other" : mimeType) + " record, " + payload.length + " bytes";
    }

    private static void putHex(Map<String, Object> info, String key, byte[] value) {
        if (value != null && value.length > 0) {
            info.put(key, Hex.encode(value));
        }
    }
}

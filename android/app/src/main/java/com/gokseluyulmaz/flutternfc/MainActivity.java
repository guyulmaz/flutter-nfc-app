package com.gokseluyulmaz.flutternfc;

import android.nfc.NfcAdapter;
import android.nfc.Tag;
import android.nfc.tech.IsoDep;
import android.nfc.tech.NfcA;
import android.nfc.tech.NfcB;
import android.nfc.tech.NfcF;
import android.nfc.tech.NfcV;
import android.nfc.tech.TagTechnology;
import android.os.Build;
import android.os.Bundle;
import android.util.Log;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.IOException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterActivity {

    // Logs never contain a UID or card data, only what happened.
    private static final String TAG = "FlutterNfc";
    private static final String CHANNEL = "nfc";
    private static final int READER_FLAGS = NfcAdapter.FLAG_READER_NFC_A
            | NfcAdapter.FLAG_READER_NFC_B
            | NfcAdapter.FLAG_READER_NFC_F
            | NfcAdapter.FLAG_READER_NFC_V;

    // Card I/O blocks, so it all runs on this one thread, in order.
    private final ExecutorService cardExecutor = Executors.newSingleThreadExecutor();
    private TagTechnology card; // used only on cardExecutor

    private NfcAdapter adapter;

    private interface CardCall {
        Object run(TagTechnology card) throws IOException;
    }

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        adapter = NfcAdapter.getDefaultAdapter(this);
        Log.i(TAG, adapter == null ? "no NFC on this device" : "NFC enabled: " + adapter.isEnabled());
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL)
                .setMethodCallHandler(this::onMethodCall);
    }

    private void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "getPlatformVersion":
                result.success("Android " + Build.VERSION.RELEASE);
                break;
            case "getCardUID":
                withCard(call.method, result, connected -> Hex.encode(connected.getTag().getId()));
                break;
            case "getCardInfo":
                withCard(call.method, result, CardInfo::read);
                break;
            case "getVersion":
                String commands = call.argument("commands");
                if (commands == null) {
                    result.error("BAD_ARGUMENT", "commands is missing", null);
                } else {
                    withCard(call.method, result, connected -> transceiveAll(connected, commands));
                }
                break;
            default:
                result.notImplemented();
        }
    }

    /** Runs a call on the card thread and answers Flutter on the main thread. */
    private void withCard(String name, MethodChannel.Result result, CardCall call) {
        cardExecutor.execute(() -> {
            if (adapter == null) {
                Log.w(TAG, name + ": no NFC");
                runOnUiThread(() -> result.error("NO_NFC", "this device has no NFC", null));
                return;
            }
            if (!isCardConnected()) {
                Log.w(TAG, name + ": no card connected");
                runOnUiThread(() -> result.error("NOT_CONNECTED", "not connected", null));
                return;
            }
            try {
                long start = System.nanoTime();
                Object response = call.run(card);
                Log.i(TAG, name + ": ok in " + (System.nanoTime() - start) / 1_000_000 + " ms");
                runOnUiThread(() -> result.success(response));
            } catch (SecurityException e) {
                // The card left during the call. The message holds its UID, so do not log it.
                Log.w(TAG, name + ": card is gone");
                card = null;
                runOnUiThread(() -> result.error("NOT_CONNECTED", "not connected", null));
            } catch (UnsupportedOperationException e) {
                Log.w(TAG, name + ": " + e.getMessage());
                runOnUiThread(() -> result.error("UNSUPPORTED_CARD", e.getMessage(), null));
            } catch (IOException | RuntimeException e) {
                Log.e(TAG, name + ": failed", e);
                runOnUiThread(() -> result.error("CARD_ERROR", e.toString(), null));
            }
        });
    }

    private boolean isCardConnected() {
        try {
            return card != null && card.isConnected();
        } catch (SecurityException e) {
            // Android throws this, instead of returning false, once it forgot the card.
            card = null;
            return false;
        }
    }

    /** Sends hex APDUs separated by '#' and returns the joined hex responses. */
    private static String transceiveAll(TagTechnology connected, String commands) throws IOException {
        if (!(connected instanceof IsoDep)) {
            throw new UnsupportedOperationException("this card type only supports reading the UID");
        }
        IsoDep isoDep = (IsoDep) connected;
        StringBuilder responses = new StringBuilder();
        for (String command : commands.split("#")) {
            String response = Hex.encode(isoDep.transceive(Hex.decode(command)));
            Log.i(TAG, "sent " + command + ", got " + response.length() / 2 + " bytes, status "
                    + response.substring(Math.max(0, response.length() - 4)));
            responses.append(response);
        }
        return responses.toString();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (adapter != null) {
            // Hands cards straight to this screen, without NFC intents.
            adapter.enableReaderMode(this, this::onTag, READER_FLAGS, null);
        }
    }

    @Override
    protected void onPause() {
        if (adapter != null) {
            adapter.disableReaderMode(this);
        }
        super.onPause();
    }

    private void onTag(Tag tag) {
        Log.i(TAG, "card found: " + String.join(", ", tag.getTechList()).replace("android.nfc.tech.", ""));
        cardExecutor.execute(() -> connect(tag));
    }

    /** Prefers IsoDep, the only one that can send the DESFire commands. */
    @Nullable
    private static TagTechnology technologyOf(Tag tag) {
        TagTechnology[] candidates = {
                IsoDep.get(tag), NfcA.get(tag), NfcB.get(tag), NfcF.get(tag), NfcV.get(tag)};
        for (TagTechnology candidate : candidates) {
            if (candidate != null) {
                return candidate;
            }
        }
        return null;
    }

    private void connect(Tag tag) {
        try {
            card = technologyOf(tag);
            if (card != null && !card.isConnected()) {
                card.connect();
            }
            Log.i(TAG, card == null ? "card type not supported"
                    : "connected through " + card.getClass().getSimpleName());
        } catch (SecurityException e) {
            Log.w(TAG, "card left before connecting");
            card = null;
        } catch (IOException | RuntimeException e) {
            Log.e(TAG, "could not connect to the card", e);
        }
    }

    @Override
    protected void onDestroy() {
        cardExecutor.shutdown();
        super.onDestroy();
    }
}

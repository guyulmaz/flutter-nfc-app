package com.gokseluyulmaz.flutternfc;

/** Converts between bytes and upper-case hex text. */
final class Hex {

    private static final char[] DIGITS = "0123456789ABCDEF".toCharArray();

    private Hex() {
    }

    static String encode(byte[] bytes) {
        char[] chars = new char[bytes.length * 2];
        for (int i = 0; i < bytes.length; i++) {
            chars[i * 2] = DIGITS[(bytes[i] & 0xF0) >>> 4];
            chars[i * 2 + 1] = DIGITS[bytes[i] & 0x0F];
        }
        return new String(chars);
    }

    static byte[] decode(String text) {
        if (text.length() % 2 != 0) {
            throw new IllegalArgumentException("Hex text must have an even number of characters");
        }
        byte[] bytes = new byte[text.length() / 2];
        for (int i = 0; i < bytes.length; i++) {
            int high = Character.digit(text.charAt(i * 2), 16);
            int low = Character.digit(text.charAt(i * 2 + 1), 16);
            if (high < 0 || low < 0) {
                throw new IllegalArgumentException("Not hex: " + text);
            }
            bytes[i] = (byte) ((high << 4) | low);
        }
        return bytes;
    }
}

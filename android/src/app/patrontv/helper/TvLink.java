package app.patrontv.helper;

import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.Base64;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/** Sends encrypted messages to the PatronTV app on a TV in the same home. */
final class TvLink {
    private static final Pattern ADDRESS =
            Pattern.compile("(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3}):(\\d{1,5})");

    final String address;
    private final byte[] key;

    private TvLink(String address, byte[] key) {
        this.address = address;
        this.key = key;
    }

    /**
     * Returns null unless the link points at a device on a home network. A login must never go anywhere else,
     * whoever made the link.
     */
    static TvLink from(String address, String secret) {
        if (address == null || secret == null) return null;
        Matcher m = ADDRESS.matcher(address);
        if (!m.matches()) return null;
        int[] n = new int[5];
        for (int i = 0; i < 5; i++) n[i] = Integer.parseInt(m.group(i + 1));
        for (int i = 0; i < 4; i++) if (n[i] > 255) return null;
        if (n[4] < 1 || n[4] > 65535) return null;
        boolean isHome = n[0] == 10 || (n[0] == 172 && n[1] >= 16 && n[1] <= 31) || (n[0] == 192 && n[1] == 168);
        if (!isHome) return null;
        try {
            byte[] key = Base64.getUrlDecoder().decode(secret);
            return key.length == 32 ? new TvLink(address, key) : null;
        } catch (IllegalArgumentException e) {
            return null;
        }
    }

    /** The nonce, the encrypted text and its tag, joined the way the TV expects. */
    static byte[] seal(byte[] key, byte[] nonce, byte[] text, String cipherName) throws Exception {
        Cipher cipher = Cipher.getInstance(cipherName);
        cipher.init(Cipher.ENCRYPT_MODE, new SecretKeySpec(key, "ChaCha20"), new IvParameterSpec(nonce));
        byte[] sealed = cipher.doFinal(text);
        byte[] box = Arrays.copyOf(nonce, nonce.length + sealed.length);
        System.arraycopy(sealed, 0, box, nonce.length, sealed.length);
        return box;
    }

    /** Sends a message and returns the TV's reply. Runs on a background thread. */
    String send(String json) throws Exception {
        byte[] nonce = new byte[12];
        new SecureRandom().nextBytes(nonce);
        byte[] box = seal(key, nonce, json.getBytes(StandardCharsets.UTF_8), "ChaCha20/Poly1305/NoPadding");
        HttpURLConnection connection = (HttpURLConnection) new URL("http://" + address + "/submit").openConnection();
        connection.setConnectTimeout(8000);
        connection.setReadTimeout(40000);
        connection.setInstanceFollowRedirects(false);
        connection.setRequestMethod("POST");
        connection.setDoOutput(true);
        try (OutputStream out = connection.getOutputStream()) {
            out.write(Base64.getEncoder().encode(box));
        }
        if (connection.getResponseCode() == 403) return "expired";
        try (InputStream in = connection.getInputStream()) {
            java.io.ByteArrayOutputStream all = new java.io.ByteArrayOutputStream();
            byte[] part = new byte[4096];
            for (int n; (n = in.read(part)) > 0 && all.size() < 65536; ) all.write(part, 0, n);
            return all.toString("UTF-8");
        }
    }
}

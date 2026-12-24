import com.android.apksig.ApkSigner;
import com.android.apksig.ApkVerifier;
import java.io.*;
import java.security.*;
import java.security.cert.X509Certificate;
import java.util.List;

class Sign {
    static X509Certificate verify(File apk) throws Exception {
        var result = new ApkVerifier.Builder(apk).build().verify();
        if (!result.isVerified()) throw new GeneralSecurityException(result.getAllErrors().toString());
        System.out.println(apk.getName()+" signature verified: v2="+result.isVerifiedUsingV2Scheme()+" v3="+result.isVerifiedUsingV3Scheme());
        return result.getSignerCertificates().get(0);
    }

    public static void main(String[] args) throws Exception {
        // The existing Android release build uses the local Android debug identity.
        char[] password = "android".toCharArray();
        var store = KeyStore.getInstance(new File(args[0]),password);
        String alias="androiddebugkey";
        var key=(PrivateKey)store.getKey(alias,password);
        var cert=(X509Certificate)store.getCertificate(alias);
        var signer = new ApkSigner.SignerConfig.Builder("jingji",key,List.of(cert)).build();
        File signed = new File(args[2]);
        new ApkSigner.Builder(List.of(signer)).setInputApk(new File(args[1])).setOutputApk(signed)
            .setV1SigningEnabled(false).setV2SigningEnabled(true).setV3SigningEnabled(true).build().sign();
        if(!verify(signed).equals(cert)) throw new GeneralSecurityException("Unexpected signing certificate");
        if(args.length>3 && new File(args[3]).exists()){
            if(!verify(new File(args[3])).equals(cert)) throw new GeneralSecurityException("Previous certificate differs");
            System.out.println("Matches previous APK signing certificate");
        }
    }
}

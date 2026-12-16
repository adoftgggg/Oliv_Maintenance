// Aperçu webcam dans un processus séparé (revue 1.21.34, C-05 option 1) : une violation d'accès dans le pilote de la caméra
// ou la pile Media Foundation (0xC0000005, exception d'état corrompu que .NET n'attrape pas) ne ferme plus que ce processus.
// - CamProxy (application) : crée une mémoire partagée nommée, y dépose la DLL native compressée (la même que celle de
//   l'application, aucun fichier écrit), lance powershell.exe avec un petit script qui la charge en mémoire et appelle
//   CamHost.Serve ; lit ensuite les images et le diagnostic dans la mémoire partagée.
// - CamHost (processus d'aperçu) : lit la caméra par Cam (Camera.cs, numéro de génération par fil), recopie chaque image
//   dans la mémoire partagée ; s'arrête sur demande de l'application ou dès que l'application a disparu.
// - CamShm : format de la mémoire partagée (en-tête de 1 Ko puis image BGRA), images et diagnostic protégés par un compteur
//   impair pendant l'écriture (lecture refaite ou ignorée si le compteur a changé).
// Syntaxe C# 5.
using System;
using System.Diagnostics;
using System.IO.MemoryMappedFiles;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Microsoft.Win32.SafeHandles;
namespace _OlivM {
public static class CamShm {
    public const int Magic = 0x4D41434F, Version = 1;
    // en-tête : marque, version, n° d'image (pair = stable), largeur, hauteur, demande d'arrêt, pouls de l'enfant, taille de
    // la DLL déposée, n° du diagnostic, longueur et texte du diagnostic (256 caractères au plus)
    public const int OffMagic = 0, OffVer = 4, OffSeq = 8, OffW = 12, OffH = 16, OffStop = 20, OffBeat = 24, OffPayload = 28;
    public const int OffDSeq = 32, OffDLen = 36, OffDTxt = 40, DiagMax = 256, Header = 1024;
    // image la plus grande transmise : 3840 x 2160 (4K), BGRA
    public const int Cap = 3840 * 2160 * 4;
    public const long Size = Header + (long)Cap;
    static IntPtr Base(MemoryMappedViewAccessor v) { return new IntPtr(v.SafeMemoryMappedViewHandle.DangerousGetHandle().ToInt64() + v.PointerOffset); }
    public static void Init(MemoryMappedViewAccessor v) { IntPtr b = Base(v); Marshal.WriteInt32(b, OffMagic, Magic); Marshal.WriteInt32(b, OffVer, Version); }
    public static bool Valid(MemoryMappedViewAccessor v) { IntPtr b = Base(v); return Marshal.ReadInt32(b, OffMagic) == Magic && Marshal.ReadInt32(b, OffVer) == Version; }
    public static int Get(MemoryMappedViewAccessor v, int off) { return Marshal.ReadInt32(Base(v), off); }
    public static void Set(MemoryMappedViewAccessor v, int off, int val) { Marshal.WriteInt32(Base(v), off, val); Thread.MemoryBarrier(); }
    // écriture d'une image (enfant) : compteur impair, taille et pixels, compteur pair suivant. false si trop grande
    public static bool WriteFrame(MemoryMappedViewAccessor v, byte[] px, int w, int h) {
        if (px == null || w <= 0 || h <= 0 || (long)w * h * 4 > Cap || px.Length < w * h * 4) return false;
        IntPtr b = Base(v); int s = Marshal.ReadInt32(b, OffSeq); if ((s & 1) != 0) s++;
        Marshal.WriteInt32(b, OffSeq, s + 1); Thread.MemoryBarrier();
        Marshal.WriteInt32(b, OffW, w); Marshal.WriteInt32(b, OffH, h);
        Marshal.Copy(px, 0, new IntPtr(b.ToInt64() + Header), w * h * 4);
        Thread.MemoryBarrier(); Marshal.WriteInt32(b, OffSeq, s + 2);
        return true;
    }
    // lecture de la dernière image (application) si nouvelle depuis seq ; tampon recyclé si même taille. null si aucune
    // image nouvelle, image en cours d'écriture ou taille hors limites (mémoire partagée jamais lue au-delà de Cap)
    public static byte[] ReadFrame(MemoryMappedViewAccessor v, ref int seq, ref byte[] buf, out int w, out int h) {
        w = 0; h = 0; IntPtr b = Base(v);
        int s1 = Marshal.ReadInt32(b, OffSeq); if (s1 == 0 || (s1 & 1) != 0 || s1 == seq) return null;
        Thread.MemoryBarrier();
        int ww = Marshal.ReadInt32(b, OffW), hh = Marshal.ReadInt32(b, OffH);
        if (ww <= 0 || hh <= 0 || (long)ww * hh * 4 > Cap) return null;
        int n = ww * hh * 4; if (buf == null || buf.Length != n) buf = new byte[n];
        Marshal.Copy(new IntPtr(b.ToInt64() + Header), buf, 0, n);
        Thread.MemoryBarrier();
        if (Marshal.ReadInt32(b, OffSeq) != s1) return null;
        seq = s1; w = ww; h = hh; return buf;
    }
    public static void WriteDiag(MemoryMappedViewAccessor v, string d) {
        if (d == null) d = ""; if (d.Length > DiagMax) d = d.Substring(0, DiagMax);
        IntPtr b = Base(v); int s = Marshal.ReadInt32(b, OffDSeq); if ((s & 1) != 0) s++;
        Marshal.WriteInt32(b, OffDSeq, s + 1); Thread.MemoryBarrier();
        Marshal.WriteInt32(b, OffDLen, d.Length);
        if (d.Length > 0) Marshal.Copy(d.ToCharArray(), 0, new IntPtr(b.ToInt64() + OffDTxt), d.Length);
        Thread.MemoryBarrier(); Marshal.WriteInt32(b, OffDSeq, s + 2);
    }
    public static string ReadDiag(MemoryMappedViewAccessor v) {
        IntPtr b = Base(v);
        for (int i = 0; i < 3; i++) {
            int s1 = Marshal.ReadInt32(b, OffDSeq); if ((s1 & 1) != 0) { Thread.Sleep(0); continue; }
            Thread.MemoryBarrier();
            int n = Marshal.ReadInt32(b, OffDLen); if (n < 0 || n > DiagMax) return "";
            char[] c = new char[n]; if (n > 0) Marshal.Copy(new IntPtr(b.ToInt64() + OffDTxt), c, 0, n);
            Thread.MemoryBarrier();
            if (Marshal.ReadInt32(b, OffDSeq) == s1) return new string(c);
        }
        return "";
    }
    // DLL native compressée déposée avant le lancement de l'enfant (zone de l'image, encore inutilisée)
    public static void WritePayload(MemoryMappedViewAccessor v, byte[] p) {
        if (p.Length > Cap) throw new ArgumentException("code natif trop grand");
        IntPtr b = Base(v); Marshal.Copy(p, 0, new IntPtr(b.ToInt64() + Header), p.Length); Marshal.WriteInt32(b, OffPayload, p.Length);
    }
}

// ---------- processus d'aperçu
public static class CamHost {
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(int access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    const int Synchronize = 0x00100000;
    // Source : "" = caméra n°idx ; essais sans caméra : "motif" (images de synthèse 320 x 240), "plantage" (une image puis
    // fin du processus avec le code 0xC0000005, comme une violation d'accès), "diag" (diagnostic seul, aucune image).
    // Codes de retour : 0 arrêt normal, 3 application introuvable, 4 mémoire partagée invalide.
    public static int Serve(string map, int idx, int ppid, string fake) {
        if (fake == null) fake = "";
        IntPtr ph = OpenProcess(Synchronize, false, ppid);
        if (ph == IntPtr.Zero) return 3;
        MemoryMappedFile m = null; MemoryMappedViewAccessor v = null; ManualResetEvent parent = null; bool cam = false;
        try {
            parent = new ManualResetEvent(false); parent.SafeWaitHandle = new SafeWaitHandle(ph, true); ph = IntPtr.Zero;
            m = MemoryMappedFile.OpenExisting(map, MemoryMappedFileRights.ReadWrite);
            v = m.CreateViewAccessor(0, CamShm.Size, MemoryMappedFileAccess.ReadWrite);
            if (!CamShm.Valid(v)) return 4;
            if (fake == "") { Cam.Start(idx); cam = true; }
            int fseq = 0, beat = 0, n = 0; string last = null; byte[] fk = null;
            Stopwatch sw = Stopwatch.StartNew(); long nextFake = 0;
            // pause de 10 ms qui guette aussi la disparition de l'application
            while (!parent.WaitOne(10)) {
                if (CamShm.Get(v, CamShm.OffStop) != 0) break;
                CamShm.Set(v, CamShm.OffBeat, ++beat);
                byte[] px = null; int w = 0, h = 0; string d = "";
                if (cam) { px = Cam.Frame(ref fseq, out w, out h); d = Cam.Diag ?? ""; }
                else if (fake == "diag") { d = "caméra introuvable"; }
                else if (sw.ElapsedMilliseconds >= nextFake) {
                    nextFake = sw.ElapsedMilliseconds + 33; w = 320; h = 240; px = FakeFrame(ref fk, w, h, n++);
                }
                if (d != last) { CamShm.WriteDiag(v, d); last = d; }
                if (px != null && !CamShm.WriteFrame(v, px, w, h)) { d = "image trop grande (" + w + " x " + h + ")"; CamShm.WriteDiag(v, d); last = d; }
                if (px != null && fake == "plantage") { Environment.Exit(unchecked((int)0xC0000005)); }
            }
            return 0;
        } finally {
            if (cam) { try { Cam.Stop(); } catch { } }
            if (v != null) v.Dispose(); if (m != null) m.Dispose(); if (parent != null) parent.Dispose();
            if (ph != IntPtr.Zero) CloseHandle(ph);
        }
    }
    // image de synthèse : dégradé qui défile (BGRA)
    public static byte[] FakeFrame(ref byte[] buf, int w, int h, int n) {
        if (buf == null || buf.Length != w * h * 4) buf = new byte[w * h * 4];
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            int i = (y * w + x) * 4; buf[i] = (byte)(x + n); buf[i + 1] = (byte)y; buf[i + 2] = (byte)(n * 4); buf[i + 3] = 255;
        }
        return buf;
    }
}

// ---------- application : lancement, lecture et arrêt du processus d'aperçu
public static class CamProxy {
    sealed class Session {
        public MemoryMappedFile M; public MemoryMappedViewAccessor V; public Process P; public byte[] Buf;
    }
    static Session Cur;
    static readonly object Lk = new object();
    // démarre l'aperçu de la caméra n°idx dans un nouveau processus (l'ancien est arrêté) ; payload = DLL native compressée
    // en base64 ($NativeDll) ; ppid : processus surveillé par l'enfant (0 = celui-ci). Renvoie "" ou le motif de l'échec.
    public static string Start(int idx, string payload, string fake, int ppid) {
        Stop(0);
        if (string.IsNullOrEmpty(payload)) return "code natif indisponible";
        if (fake == null) fake = "";
        if (fake != "" && fake != "motif" && fake != "plantage" && fake != "diag") return "source inconnue";
        if (ppid <= 0) ppid = Process.GetCurrentProcess().Id;
        string map = "Local\\OlivM_Cam_" + Guid.NewGuid().ToString("N");
        Session s = new Session();
        try {
            s.M = MemoryMappedFile.CreateNew(map, CamShm.Size, MemoryMappedFileAccess.ReadWrite);
            s.V = s.M.CreateViewAccessor(0, CamShm.Size, MemoryMappedFileAccess.ReadWrite);
            CamShm.Init(s.V); CamShm.WritePayload(s.V, Convert.FromBase64String(payload));
            string ps = "$m=[IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('" + map + "');$v=$m.CreateViewAccessor();" +
                "$n=$v.ReadInt32(" + CamShm.OffPayload + ");$b=[byte[]]::new($n);" +
                "[Runtime.InteropServices.Marshal]::Copy([IntPtr]($v.SafeMemoryMappedViewHandle.DangerousGetHandle().ToInt64()+$v.PointerOffset+" + CamShm.Header + "),$b,0,$n);$v.Dispose();$m.Dispose();" +
                "$z=[IO.Compression.GZipStream]::new([IO.MemoryStream]::new($b),[IO.Compression.CompressionMode]::Decompress);$o=[IO.MemoryStream]::new();$z.CopyTo($o);$z.Dispose();" +
                "[void][Reflection.Assembly]::Load($o.ToArray());[Environment]::Exit([_OlivM.CamHost]::Serve('" + map + "'," + idx + "," + ppid + ",'" + fake + "'))";
            ProcessStartInfo psi = new ProcessStartInfo(System.IO.Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand " + Convert.ToBase64String(Encoding.Unicode.GetBytes(ps)));
            psi.UseShellExecute = false; psi.CreateNoWindow = true;
            s.P = Process.Start(psi);
            lock (Lk) Cur = s;
            return "";
        } catch (Exception e) {
            if (s.V != null) s.V.Dispose(); if (s.M != null) s.M.Dispose(); if (s.P != null) s.P.Dispose();
            return e.Message;
        }
    }
    public static string Start(int idx, string payload) { return Start(idx, payload, "", 0); }
    // dernière image (BGRA, w x h) si nouvelle depuis seq ; null sinon (à recopier aussitôt : le tampon est recyclé).
    // Lectures sous verrou : la vue n'est jamais libérée par Stop pendant une copie
    public static byte[] Frame(ref int seq, out int w, out int h) {
        w = 0; h = 0;
        lock (Lk) { Session s = Cur; if (s == null) return null; return CamShm.ReadFrame(s.V, ref seq, ref s.Buf, out w, out h); }
    }
    public static string Diag() { lock (Lk) { Session s = Cur; return s == null ? "" : CamShm.ReadDiag(s.V); } }
    // 0 aucun aperçu, 1 en cours, 2 processus terminé normalement, 3 processus arrêté anormalement après son démarrage
    // (plantage du pilote : code dans ExitCode), 4 processus terminé avant d'avoir démarré l'aperçu (lancement impossible)
    public static int State() {
        lock (Lk) {
            Session s = Cur; if (s == null) return 0;
            try {
                if (!s.P.HasExited) return 1;
                if (s.P.ExitCode == 0) return 2;
                return CamShm.Get(s.V, CamShm.OffBeat) > 0 ? 3 : 4;
            } catch { return 3; }
        }
    }
    public static int ExitCode() { Session s = Cur; try { return (s != null && s.P.HasExited) ? s.P.ExitCode : 0; } catch { return 0; } }
    public static int ChildId() { Session s = Cur; try { return s == null ? 0 : s.P.Id; } catch { return 0; } }
    // arrêt : demande dans la mémoire partagée, processus tué s'il n'a pas fini dans le délai. waitMs = 0 : attente et
    // arrêt forcé sur un fil à part (fenêtre jamais figée) ; sinon attente ici (fermeture de l'application).
    public static void Stop(int waitMs) {
        Session s;
        lock (Lk) {
            s = Cur; Cur = null;
            if (s == null) return;
            try { CamShm.Set(s.V, CamShm.OffStop, 1); } catch { }
            // vue et mémoire de l'application libérées tout de suite : l'enfant garde les siennes jusqu'à sa fin
            try { s.V.Dispose(); } catch { } try { s.M.Dispose(); } catch { }
        }
        Process p = s.P; if (p == null) return;
        if (waitMs > 0) { End(p, waitMs); return; }
        Thread t = new Thread(() => End(p, 2000)); t.IsBackground = true; t.Start();
    }
    static void End(Process p, int ms) {
        try { if (!p.WaitForExit(ms)) { p.Kill(); p.WaitForExit(1000); } } catch { }
        try { p.Dispose(); } catch { }
    }
}
}

package com.facework.patcher;

import com.android.tools.smali.dexlib2.DexFileFactory;
import com.android.tools.smali.dexlib2.Opcode;
import com.android.tools.smali.dexlib2.Opcodes;
import com.android.tools.smali.dexlib2.base.reference.BaseMethodReference;
import com.android.tools.smali.dexlib2.base.reference.BaseTypeReference;
import com.android.tools.smali.dexlib2.builder.BuilderInstruction;
import com.android.tools.smali.dexlib2.builder.Label;
import com.android.tools.smali.dexlib2.builder.MethodLocation;
import com.android.tools.smali.dexlib2.builder.MutableMethodImplementation;
import com.android.tools.smali.dexlib2.builder.instruction.BuilderInstruction10x;
import com.android.tools.smali.dexlib2.builder.instruction.BuilderInstruction11x;
import com.android.tools.smali.dexlib2.builder.instruction.BuilderInstruction21t;
import com.android.tools.smali.dexlib2.builder.instruction.BuilderInstruction22b;
import com.android.tools.smali.dexlib2.builder.instruction.BuilderInstruction22c;
import com.android.tools.smali.dexlib2.builder.instruction.BuilderInstruction35c;
import com.android.tools.smali.dexlib2.iface.ClassDef;
import com.android.tools.smali.dexlib2.iface.DexFile;
import com.android.tools.smali.dexlib2.iface.Method;
import com.android.tools.smali.dexlib2.iface.MethodImplementation;
import com.android.tools.smali.dexlib2.iface.instruction.Instruction;
import com.android.tools.smali.dexlib2.iface.instruction.OneRegisterInstruction;
import com.android.tools.smali.dexlib2.iface.instruction.ReferenceInstruction;
import com.android.tools.smali.dexlib2.iface.instruction.formats.Instruction21c;
import com.android.tools.smali.dexlib2.iface.instruction.formats.Instruction21t;
import com.android.tools.smali.dexlib2.iface.instruction.formats.Instruction35c;
import com.android.tools.smali.dexlib2.iface.reference.FieldReference;
import com.android.tools.smali.dexlib2.iface.reference.MethodReference;
import com.android.tools.smali.dexlib2.iface.reference.StringReference;
import com.android.tools.smali.dexlib2.immutable.reference.ImmutableMethodReference;
import com.android.tools.smali.dexlib2.rewriter.DexRewriter;
import com.android.tools.smali.dexlib2.rewriter.MethodImplementationRewriter;
import com.android.tools.smali.dexlib2.rewriter.MethodRewriter;
import com.android.tools.smali.dexlib2.rewriter.Rewriter;
import com.android.tools.smali.dexlib2.rewriter.RewriterModule;
import com.android.tools.smali.dexlib2.rewriter.Rewriters;
import com.android.tools.smali.dexlib2.writer.io.MemoryDataStore;
import com.android.tools.smali.dexlib2.writer.pool.DexPool;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.FilterOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Arrays;
import java.util.Collections;
import java.util.Enumeration;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.zip.CRC32;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;
import java.util.zip.ZipOutputStream;

/**
 * On-device (and host-verifiable) dexlib2 patcher for Android services.jar.
 *
 * Usage:
 *   ServicesPatcher <stock services.jar> <sense-classes.dex> <output services.jar>
 *
 * Exit codes:
 *   0  - patched successfully
 *   10 - input jar already contains SenseHooks (idempotent skip)
 *   1+ - error (output file is not left behind)
 */
public final class ServicesPatcher {

    private static final String HOOK_CLS = "Lcom/android/server/biometrics/sensors/face/sense/SenseHooks;";
    private static final String PERM_INTERNAL = "android.permission.USE_BIOMETRIC_INTERNAL";

    private static final String CLS_AUTH = "Lcom/android/server/biometrics/AuthService;";
    private static final String CLS_AUTH_IMPL = "Lcom/android/server/biometrics/AuthService$AuthServiceImpl;";
    private static final String CLS_BIO_WRAP = "Lcom/android/server/biometrics/BiometricService$BiometricServiceWrapper;";
    private static final String CLS_FACE_WRAP = "Lcom/android/server/biometrics/sensors/face/FaceService$FaceServiceWrapper;";
    private static final String CLS_FP_1 = "Lcom/android/server/biometrics/sensors/fingerprint/FingerprintService$1;";
    private static final String CLS_UTILS = "Lcom/android/server/biometrics/Utils;";

    private static final Set<String> ENFORCE_BYPASS_CLASSES = new HashSet<>(Arrays.asList(
            CLS_FACE_WRAP, CLS_BIO_WRAP, CLS_AUTH_IMPL
    ));

    private static final MethodReference REF_ENFORCE_INTERNAL = new ImmutableMethodReference(
            HOOK_CLS, "enforceInternal", Collections.emptyList(), "V");
    private static final MethodReference REF_CAN_USE_PROVIDER = new ImmutableMethodReference(
            HOOK_CLS, "canUseProvider", Collections.emptyList(), "Z");
    private static final MethodReference REF_GET_PROVIDERS = new ImmutableMethodReference(
            HOOK_CLS, "getProviders",
            Collections.singletonList("Lcom/android/server/biometrics/sensors/face/FaceService;"),
            "Ljava/util/List;");
    private static final MethodReference REF_HAS_INTERNAL = new ImmutableMethodReference(
            HOOK_CLS, "hasInternal",
            Collections.singletonList("Landroid/content/Context;"),
            "Z");

    private static final Pattern DEX_ENTRY = Pattern.compile("^classes(\\d*)\\.dex$");

    private boolean patchedRegisterFaceSensors;
    private boolean patchedGetProviders;
    private boolean patchedRegisterAuthenticators;
    private boolean patchedHasInternal;
    private int enforceBypassCount;
    private int directCheckCount;

    public static void main(String[] args) {
        if (args.length != 3) {
            System.err.println("Usage: ServicesPatcher <input services.jar> <sense-classes.dex> <output services.jar>");
            System.exit(2);
        }
        File inJar = new File(args[0]);
        File senseDex = new File(args[1]);
        File outJar = new File(args[2]);
        try {
            int rc = new ServicesPatcher().run(inJar, senseDex, outJar);
            System.exit(rc);
        } catch (Throwable t) {
            t.printStackTrace(System.err);
            if (outJar.exists()) {
                // Never leave a partial output jar behind.
                //noinspection ResultOfMethodCallIgnored
                outJar.delete();
            }
            System.exit(1);
        }
    }

    private int run(File inJar, File senseDex, File outJar) throws IOException {
        if (!inJar.isFile()) {
            throw new IOException("Input services.jar not found: " + inJar);
        }
        if (!senseDex.isFile()) {
            throw new IOException("sense-classes.dex not found: " + senseDex);
        }

        int maxDexIdx = 1;
        String targetDexEntry = null;
        Opcodes opcodes = null;

        // 1. Scan all dex entries: check idempotency, locate target classes, find next dex index.
        try (ZipFile zf = new ZipFile(inJar)) {
            Enumeration<? extends ZipEntry> entries = zf.entries();
            while (entries.hasMoreElements()) {
                ZipEntry e = entries.nextElement();
                Matcher m = DEX_ENTRY.matcher(e.getName());
                if (!m.matches()) {
                    continue;
                }
                int idx = m.group(1).isEmpty() ? 1 : Integer.parseInt(m.group(1));
                if (idx > maxDexIdx) {
                    maxDexIdx = idx;
                }
                DexFile df = DexFileFactory.loadDexEntry(inJar, e.getName(), true, Opcodes.getDefault()).getDexFile();
                for (ClassDef cd : df.getClasses()) {
                    String t = cd.getType();
                    if (HOOK_CLS.equals(t)) {
                        System.out.println("SKIP: input jar already contains " + HOOK_CLS + " in " + e.getName());
                        return 10;
                    }
                    if (CLS_FACE_WRAP.equals(t)) {
                        targetDexEntry = e.getName();
                        opcodes = df.getOpcodes();
                    }
                }
            }
        }

        if (targetDexEntry == null) {
            throw new IllegalStateException("Could not locate " + CLS_FACE_WRAP + " in " + inJar);
        }

        System.out.println("Patching " + targetDexEntry + " in " + inJar.getName()
                + " (next dex will be classes" + (maxDexIdx + 1) + ".dex)");

        // 2. Load and rewrite the target dex (DexRewriter is lazy, so serialize into memory first
        //    to force all method/class rewriters to execute before validating hook counts).
        DexFile origDex = DexFileFactory.loadDexEntry(inJar, targetDexEntry, true, opcodes).getDexFile();
        DexRewriter rewriter = createRewriter();
        DexFile newDex = rewriter.getDexFileRewriter().rewrite(origDex);
        MemoryDataStore store = new MemoryDataStore();
        DexPool.writeTo(store, newDex);

        // 3. Verify every critical hook matched.
        System.out.println("  AuthService.registerFaceSensors:            " + patchedRegisterFaceSensors);
        System.out.println("  FaceServiceWrapper.getProviders:            " + patchedGetProviders);
        System.out.println("  FaceServiceWrapper.registerAuthenticators:  " + patchedRegisterAuthenticators);
        System.out.println("  Utils.hasInternalPermission:                " + patchedHasInternal);
        System.out.println("  _enforcePermission bypasses:                " + enforceBypassCount);
        System.out.println("  direct USE_BIOMETRIC_INTERNAL rewrites:     " + directCheckCount);

        if (!patchedRegisterFaceSensors || !patchedGetProviders || !patchedRegisterAuthenticators
                || !patchedHasInternal || enforceBypassCount == 0) {
            throw new IllegalStateException("One or more required Sense hooks failed to match this ROM's services.jar");
        }

        // 4. Extract rewritten dex bytes.
        byte[] patchedDexBytes = Arrays.copyOf(store.getBuffer(), store.getSize());
        byte[] senseDexBytes = Files.readAllBytes(senseDex.toPath());
        String newDexName = "classes" + (maxDexIdx + 1) + ".dex";

        // 5. Assemble output jar with 4-byte aligned STORED dex entries.
        File parent = outJar.getParentFile();
        if (parent != null && !parent.exists() && !parent.mkdirs()) {
            throw new IOException("Could not create parent dir: " + parent);
        }
        writeAlignedJar(inJar, targetDexEntry, patchedDexBytes, newDexName, senseDexBytes, outJar);
        System.out.println("OK: wrote " + outJar + " (" + outJar.length() + " bytes, appended " + newDexName + ")");
        return 0;
    }

    private DexRewriter createRewriter() {
        return new DexRewriter(new RewriterModule() {
            @Override
            public Rewriter<Method> getMethodRewriter(Rewriters rewriters) {
                return new MethodRewriter(rewriters) {
                    @Override
                    public Method rewrite(Method method) {
                        final String owner = method.getDefiningClass();
                        final String name = method.getName();
                        final List<? extends CharSequence> params = method.getParameterTypes();
                        final String ret = method.getReturnType();
                        final MethodImplementation impl = method.getImplementation();
                        if (impl == null) {
                            return super.rewrite(method);
                        }

                        if (CLS_UTILS.equals(owner) && "hasInternalPermission".equals(name)
                                && params.size() == 1
                                && "Landroid/content/Context;".equals(params.get(0).toString())
                                && "Z".equals(ret)) {
                            patchedHasInternal = true;
                            return new RewrittenMethod(method) {
                                @Override
                                public MethodImplementation getImplementation() {
                                    return rewriteHasInternalPermission(impl);
                                }
                            };
                        }

                        if (CLS_AUTH.equals(owner) && "registerFaceSensors".equals(name)) {
                            return new RewrittenMethod(method) {
                                @Override
                                public MethodImplementation getImplementation() {
                                    return rewriteRegisterFaceSensors(impl);
                                }
                            };
                        }

                        if (CLS_FACE_WRAP.equals(owner) && "getProviders".equals(name)
                                && params.size() == 1
                                && "Landroid/hardware/face/FaceSensorConfigurations;".equals(params.get(0).toString())
                                && "Ljava/util/List;".equals(ret)) {
                            return new RewrittenMethod(method) {
                                @Override
                                public MethodImplementation getImplementation() {
                                    return rewriteGetProviders(impl);
                                }
                            };
                        }

                        if (CLS_FACE_WRAP.equals(owner) && "registerAuthenticators".equals(name)) {
                            return new RewrittenMethod(method) {
                                @Override
                                public MethodImplementation getImplementation() {
                                    return rewriteRegisterAuthenticators(impl);
                                }
                            };
                        }

                        return super.rewrite(method);
                    }
                };
            }

            @Override
            public Rewriter<MethodImplementation> getMethodImplementationRewriter(Rewriters rewriters) {
                return new MethodImplementationRewriter(rewriters) {
                    // Handled explicitly in getMethodRewriter for special methods;
                    // general instruction rewrites happen via ClassDef scanning below.
                };
            }

            @Override
            public Rewriter<ClassDef> getClassDefRewriter(Rewriters rewriters) {
                final Rewriter<ClassDef> base = super.getClassDefRewriter(rewriters);
                return new Rewriter<ClassDef>() {
                    @Override
                    public ClassDef rewrite(ClassDef classDef) {
                        String type = classDef.getType();
                        boolean needsEnforceBypass = ENFORCE_BYPASS_CLASSES.contains(type);
                        boolean needsDirectChecks = CLS_FACE_WRAP.equals(type)
                                || CLS_AUTH.equals(type)
                                || CLS_AUTH_IMPL.equals(type)
                                || CLS_FP_1.equals(type);
                        if (!needsEnforceBypass && !needsDirectChecks) {
                            return base.rewrite(classDef);
                        }
                        return new RewritingClassWrapper(base.rewrite(classDef), needsEnforceBypass, needsDirectChecks);
                    }
                };
            }
        });
    }

    private final class RewritingClassWrapper extends BaseTypeReference implements ClassDef {
        private final ClassDef delegate;
        private final boolean bypassEnforce;
        private final boolean directChecks;

        RewritingClassWrapper(ClassDef delegate, boolean bypassEnforce, boolean directChecks) {
            this.delegate = delegate;
            this.bypassEnforce = bypassEnforce;
            this.directChecks = directChecks;
        }

        @Override public String getType() { return delegate.getType(); }
        @Override public int getAccessFlags() { return delegate.getAccessFlags(); }
        @Override public String getSuperclass() { return delegate.getSuperclass(); }
        @Override public List<String> getInterfaces() { return delegate.getInterfaces(); }
        @Override public String getSourceFile() { return delegate.getSourceFile(); }
        @Override public Set<? extends com.android.tools.smali.dexlib2.iface.Annotation> getAnnotations() { return delegate.getAnnotations(); }
        @Override public Iterable<? extends com.android.tools.smali.dexlib2.iface.Field> getStaticFields() { return delegate.getStaticFields(); }
        @Override public Iterable<? extends com.android.tools.smali.dexlib2.iface.Field> getInstanceFields() { return delegate.getInstanceFields(); }
        @Override public Iterable<? extends com.android.tools.smali.dexlib2.iface.Field> getFields() { return delegate.getFields(); }

        @Override
        public Iterable<? extends Method> getDirectMethods() {
            return wrapMethods(delegate.getDirectMethods());
        }

        @Override
        public Iterable<? extends Method> getVirtualMethods() {
            return wrapMethods(delegate.getVirtualMethods());
        }

        @Override
        public Iterable<? extends Method> getMethods() {
            return wrapMethods(delegate.getMethods());
        }

        private Iterable<? extends Method> wrapMethods(Iterable<? extends Method> src) {
            java.util.ArrayList<Method> out = new java.util.ArrayList<>();
            for (final Method m : src) {
                final MethodImplementation impl = m.getImplementation();
                if (impl == null || (CLS_UTILS.equals(m.getDefiningClass()) && "hasInternalPermission".equals(m.getName()))) {
                    out.add(m);
                    continue;
                }
                final MethodImplementation patched = rewritePermissionChecks(impl, bypassEnforce, directChecks);
                if (patched == impl) {
                    out.add(m);
                } else {
                    out.add(new RewritingMethodWrapper(m, patched));
                }
            }
            return out;
        }
    }

    private static final class RewritingMethodWrapper extends BaseMethodReference implements Method {
        private final Method m;
        private final MethodImplementation patched;

        RewritingMethodWrapper(Method m, MethodImplementation patched) {
            this.m = m;
            this.patched = patched;
        }

        @Override public String getDefiningClass() { return m.getDefiningClass(); }
        @Override public String getName() { return m.getName(); }
        @Override public List<? extends com.android.tools.smali.dexlib2.iface.MethodParameter> getParameters() { return m.getParameters(); }
        @Override public List<? extends CharSequence> getParameterTypes() { return m.getParameterTypes(); }
        @Override public String getReturnType() { return m.getReturnType(); }
        @Override public int getAccessFlags() { return m.getAccessFlags(); }
        @Override public Set<? extends com.android.tools.smali.dexlib2.iface.Annotation> getAnnotations() { return m.getAnnotations(); }
        @Override public Set<com.android.tools.smali.dexlib2.HiddenApiRestriction> getHiddenApiRestrictions() { return m.getHiddenApiRestrictions(); }
        @Override public MethodImplementation getImplementation() { return patched; }
    }

    private MethodImplementation rewriteHasInternalPermission(MethodImplementation orig) {
        MutableMethodImplementation mi = new MutableMethodImplementation(orig);
        // Clear existing instructions and replace with:
        //   invoke-static {p0}, SenseHooks;->hasInternal(Context;)Z
        //   move-result p0
        //   return p0
        int count = mi.getInstructions().size();
        for (int i = count - 1; i >= 0; i--) {
            mi.removeInstruction(i);
        }
        int p0 = Math.max(0, orig.getRegisterCount() - 1);
        mi.addInstruction(new BuilderInstruction35c(Opcode.INVOKE_STATIC, 1, p0, 0, 0, 0, 0, REF_HAS_INTERNAL));
        mi.addInstruction(new BuilderInstruction11x(Opcode.MOVE_RESULT, p0));
        mi.addInstruction(new BuilderInstruction11x(Opcode.RETURN, p0));
        return mi;
    }

    private MethodImplementation rewriteRegisterFaceSensors(MethodImplementation orig) {
        MutableMethodImplementation mi = new MutableMethodImplementation(orig);
        List<BuilderInstruction> insns = mi.getInstructions();

        // Find the target label of the "non-empty sensor arrays" branch (CP3A: if-nez v0, :cond_1).
        // Anchor: first const-string "AuthService", followed within a few insns by if-nez -> :target.
        // Fallback: first const-string "No face sensors." (older AOSP).
        Label targetLabel = null;
        int injectIdx = -1;

        for (int i = 0; i < insns.size(); i++) {
            BuilderInstruction insn = insns.get(i);
            if (insn instanceof ReferenceInstruction) {
                Object ref = ((ReferenceInstruction) insn).getReference();
                if (ref instanceof StringReference) {
                    String s = ((StringReference) ref).getString();
                    if ("AuthService".equals(s) && i + 5 < insns.size()) {
                        for (int j = i + 1; j < Math.min(insns.size(), i + 8); j++) {
                            if (insns.get(j).getOpcode() == Opcode.IF_NEZ && insns.get(j) instanceof BuilderInstruction21t) {
                                targetLabel = ((BuilderInstruction21t) insns.get(j)).getTarget();
                                injectIdx = i + 1;
                                break;
                            }
                        }
                        if (targetLabel != null) {
                            break;
                        }
                    }
                    if ("No face sensors.".equals(s) && targetLabel == null) {
                        // Legacy anchor: find the earlier if-nez targeting :cond_1.
                        for (int j = 0; j < i; j++) {
                            if (insns.get(j).getOpcode() == Opcode.IF_NEZ && insns.get(j) instanceof BuilderInstruction21t) {
                                targetLabel = ((BuilderInstruction21t) insns.get(j)).getTarget();
                                injectIdx = i;
                                break;
                            }
                        }
                    }
                }
            }
        }

        if (targetLabel == null || injectIdx < 0) {
            return orig;
        }

        // Use v0 (always free right after const-string v1, "AuthService" before array-length checks).
        mi.addInstruction(injectIdx, new BuilderInstruction21t(Opcode.IF_NEZ, 0, targetLabel));
        mi.addInstruction(injectIdx, new BuilderInstruction11x(Opcode.MOVE_RESULT, 0));
        mi.addInstruction(injectIdx, new BuilderInstruction35c(Opcode.INVOKE_STATIC, 0, 0, 0, 0, 0, 0, REF_CAN_USE_PROVIDER));
        patchedRegisterFaceSensors = true;
        return mi;
    }

    private MethodImplementation rewriteGetProviders(MethodImplementation orig) {
        MutableMethodImplementation mi = new MutableMethodImplementation(orig);
        List<BuilderInstruction> insns = mi.getInstructions();

        // Locate the this$0 field reference (FaceService$FaceServiceWrapper -> FaceService).
        FieldReference this0Ref = null;
        for (BuilderInstruction insn : insns) {
            if (insn.getOpcode() == Opcode.IGET_OBJECT && insn instanceof ReferenceInstruction) {
                Object ref = ((ReferenceInstruction) insn).getReference();
                if (ref instanceof FieldReference) {
                    FieldReference fr = (FieldReference) ref;
                    if (CLS_FACE_WRAP.equals(fr.getDefiningClass()) && "this$0".equals(fr.getName())) {
                        this0Ref = fr;
                        break;
                    }
                }
            }
        }
        if (this0Ref == null) {
            return orig;
        }

        // In FaceServiceWrapper.getProviders(FaceSensorConfigurations), locals >= 2 (p0 = registerCount - 2).
        int p0 = Math.max(0, orig.getRegisterCount() - 2);
        if (p0 < 1) {
            return orig;
        }

        Label fallthrough = mi.newLabelForIndex(0);
        mi.addInstruction(0, new BuilderInstruction11x(Opcode.RETURN_OBJECT, 0));
        mi.addInstruction(0, new BuilderInstruction21t(Opcode.IF_EQZ, 0, fallthrough));
        mi.addInstruction(0, new BuilderInstruction11x(Opcode.MOVE_RESULT_OBJECT, 0));
        mi.addInstruction(0, new BuilderInstruction35c(Opcode.INVOKE_STATIC, 1, 0, 0, 0, 0, 0, REF_GET_PROVIDERS));
        mi.addInstruction(0, new BuilderInstruction22c(Opcode.IGET_OBJECT, 0, p0, this0Ref));
        patchedGetProviders = true;
        return mi;
    }

    private MethodImplementation rewriteRegisterAuthenticators(MethodImplementation orig) {
        MutableMethodImplementation mi = new MutableMethodImplementation(orig);
        List<BuilderInstruction> insns = mi.getInstructions();

        for (int i = 0; i + 2 < insns.size(); i++) {
            BuilderInstruction insn = insns.get(i);
            if (insn instanceof ReferenceInstruction) {
                Object ref = ((ReferenceInstruction) insn).getReference();
                if (ref instanceof MethodReference) {
                    MethodReference mr = (MethodReference) ref;
                    if ("hasSensorConfigurations".equals(mr.getName())
                            && insns.get(i + 1).getOpcode() == Opcode.MOVE_RESULT
                            && insns.get(i + 2).getOpcode() == Opcode.IF_NEZ
                            && insns.get(i + 2) instanceof BuilderInstruction21t) {
                        int reg = ((OneRegisterInstruction) insns.get(i + 1)).getRegisterA();
                        Label target = ((BuilderInstruction21t) insns.get(i + 2)).getTarget();
                        int at = i + 3;
                        mi.addInstruction(at, new BuilderInstruction21t(Opcode.IF_NEZ, reg, target));
                        mi.addInstruction(at, new BuilderInstruction11x(Opcode.MOVE_RESULT, reg));
                        mi.addInstruction(at, new BuilderInstruction35c(Opcode.INVOKE_STATIC, 0, 0, 0, 0, 0, 0, REF_CAN_USE_PROVIDER));
                        patchedRegisterAuthenticators = true;
                        return mi;
                    }
                }
            }
        }
        return orig;
    }

    private MethodImplementation rewritePermissionChecks(MethodImplementation orig,
                                                         boolean bypassEnforce,
                                                         boolean directChecks) {
        MutableMethodImplementation mi = new MutableMethodImplementation(orig);
        List<BuilderInstruction> insns = mi.getInstructions();
        boolean changed = false;

        // Pass 1: _enforcePermission()V invoke-super -> SenseHooks.enforceInternal()V
        if (bypassEnforce) {
            for (int i = 0; i < insns.size(); i++) {
                BuilderInstruction insn = insns.get(i);
                if (insn.getOpcode() == Opcode.INVOKE_SUPER && insn instanceof ReferenceInstruction) {
                    Object ref = ((ReferenceInstruction) insn).getReference();
                    if (ref instanceof MethodReference) {
                        MethodReference mr = (MethodReference) ref;
                        if (mr.getName().endsWith("_enforcePermission")
                                && mr.getParameterTypes().isEmpty()
                                && "V".equals(mr.getReturnType())) {
                            mi.replaceInstruction(i, new BuilderInstruction35c(
                                    Opcode.INVOKE_STATIC, 0, 0, 0, 0, 0, 0, REF_ENFORCE_INTERNAL));
                            enforceBypassCount++;
                            changed = true;
                        }
                    }
                }
            }
        }

        // Pass 2: direct USE_BIOMETRIC_INTERNAL checks
        if (directChecks) {
            for (int i = 0; i < insns.size(); i++) {
                BuilderInstruction insn = insns.get(i);
                if (insn.getOpcode() != Opcode.CONST_STRING && insn.getOpcode() != Opcode.CONST_STRING_JUMBO) {
                    continue;
                }
                if (!(insn instanceof ReferenceInstruction)) {
                    continue;
                }
                Object ref = ((ReferenceInstruction) insn).getReference();
                if (!(ref instanceof StringReference) || !PERM_INTERNAL.equals(((StringReference) ref).getString())) {
                    continue;
                }
                int permReg = ((OneRegisterInstruction) insn).getRegisterA();

                // Look ahead 1-3 instructions for the permission check call using permReg.
                for (int j = i + 1; j < Math.min(insns.size(), i + 4); j++) {
                    BuilderInstruction call = insns.get(j);
                    if (!(call instanceof Instruction35c) || !(call instanceof ReferenceInstruction)) {
                        continue;
                    }
                    Object cref = ((ReferenceInstruction) call).getReference();
                    if (!(cref instanceof MethodReference)) {
                        continue;
                    }
                    MethodReference mr = (MethodReference) cref;
                    Instruction35c c35 = (Instruction35c) call;

                    // Case A: Utils.checkPermission(ctx, perm) -> SenseHooks.enforceInternal()
                    if ("Lcom/android/server/biometrics/Utils;".equals(mr.getDefiningClass())
                            && "checkPermission".equals(mr.getName())
                            && c35.getRegisterCount() == 2
                            && c35.getRegisterD() == permReg) {
                        mi.replaceInstruction(j, new BuilderInstruction35c(
                                Opcode.INVOKE_STATIC, 0, 0, 0, 0, 0, 0, REF_ENFORCE_INTERNAL));
                        directCheckCount++;
                        changed = true;
                        break;
                    }

                    // Case B: Context.enforceCallingOrSelfPermission(perm, msg) -> SenseHooks.enforceInternal()
                    if ("Landroid/content/Context;".equals(mr.getDefiningClass())
                            && "enforceCallingOrSelfPermission".equals(mr.getName())
                            && c35.getRegisterCount() >= 2
                            && c35.getRegisterD() == permReg) {
                        mi.replaceInstruction(j, new BuilderInstruction35c(
                                Opcode.INVOKE_STATIC, 0, 0, 0, 0, 0, 0, REF_ENFORCE_INTERNAL));
                        directCheckCount++;
                        changed = true;
                        break;
                    }

                    // Case C: Context.checkCallingOrSelfPermission(perm)I; move-result dst
                    //   -> SenseHooks.hasInternal(ctx)Z; move-result dst; xor-int/lit8 dst, dst, 1
                    if ("Landroid/content/Context;".equals(mr.getDefiningClass())
                            && "checkCallingOrSelfPermission".equals(mr.getName())
                            && c35.getRegisterCount() == 2
                            && c35.getRegisterD() == permReg
                            && j + 1 < insns.size()
                            && insns.get(j + 1).getOpcode() == Opcode.MOVE_RESULT) {
                        int ctxReg = c35.getRegisterC();
                        int dstReg = ((OneRegisterInstruction) insns.get(j + 1)).getRegisterA();
                        mi.replaceInstruction(j, new BuilderInstruction35c(
                                Opcode.INVOKE_STATIC, 1, ctxReg, 0, 0, 0, 0, REF_HAS_INTERNAL));
                        mi.addInstruction(j + 2, new BuilderInstruction22b(
                                Opcode.XOR_INT_LIT8, dstReg, dstReg, 1));
                        directCheckCount++;
                        changed = true;
                        break;
                    }
                }
            }
        }

        return changed ? mi : orig;
    }

    private static void writeAlignedJar(File inJar,
                                        String replacedEntry,
                                        byte[] replacedBytes,
                                        String extraEntry,
                                        byte[] extraBytes,
                                        File outJar) throws IOException {
        try (ZipFile zf = new ZipFile(inJar);
             CountingOutputStream cos = new CountingOutputStream(new FileOutputStream(outJar));
             ZipOutputStream zos = new ZipOutputStream(cos)) {
            Enumeration<? extends ZipEntry> entries = zf.entries();
            while (entries.hasMoreElements()) {
                ZipEntry src = entries.nextElement();
                String name = src.getName();
                byte[] data = name.equals(replacedEntry) ? replacedBytes : readAll(zf.getInputStream(src));
                boolean store = (src.getMethod() == ZipEntry.STORED) || name.endsWith(".dex");
                writeEntry(zos, cos, name, data, src.getTime(), store);
            }
            writeEntry(zos, cos, extraEntry, extraBytes, 1767225600000L, true);
        }
    }

    private static void writeEntry(ZipOutputStream zos,
                                   CountingOutputStream cos,
                                   String name,
                                   byte[] data,
                                   long time,
                                   boolean store) throws IOException {
        ZipEntry e = new ZipEntry(name);
        if (time > 0) {
            e.setTime(time);
        }
        if (store) {
            e.setMethod(ZipEntry.STORED);
            e.setSize(data.length);
            e.setCompressedSize(data.length);
            CRC32 crc = new CRC32();
            crc.update(data);
            e.setCrc(crc.getValue());
            // 4-byte align uncompressed entry payload (same guarantee as zipalign -p 4 for dex files).
            zos.flush();
            long headerStart = cos.count;
            int nameLen = name.getBytes(StandardCharsets.UTF_8).length;
            int pad = (int) ((4 - ((headerStart + 30 + nameLen) % 4)) % 4);
            if (pad > 0) {
                e.setExtra(new byte[pad]);
            }
        }
        zos.putNextEntry(e);
        zos.write(data);
        zos.closeEntry();
    }

    private static byte[] readAll(InputStream in) throws IOException {
        try (InputStream is = in; ByteArrayOutputStream bos = new ByteArrayOutputStream()) {
            byte[] buf = new byte[16384];
            int n;
            while ((n = is.read(buf)) != -1) {
                bos.write(buf, 0, n);
            }
            return bos.toByteArray();
        }
    }

    private static final class CountingOutputStream extends FilterOutputStream {
        long count;

        CountingOutputStream(OutputStream out) {
            super(out);
        }

        @Override
        public void write(int b) throws IOException {
            out.write(b);
            count++;
        }

        @Override
        public void write(byte[] b, int off, int len) throws IOException {
            out.write(b, off, len);
            count += len;
        }
    }
}

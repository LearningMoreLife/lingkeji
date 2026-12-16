package com.zhanbu.lingqianji;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.UriPermission;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.DocumentsContract;
import android.provider.MediaStore;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * 备份文件写到用户看得见的 Download/灵签记备份。
 *
 * 为什么不写 App 私有目录：备份的价值一半在「手机出事后还能拿出来」，
 * 私有目录卸载即消失，用户也没法用文件管理器拷到电脑。
 *
 * Android 10 起不需要任何权限，走 MediaStore 的 Downloads 集合；10 以下
 * 只能按路径直写，需要存储权限。两条路都对外只暴露「按文件名写 / 列 / 删」。
 *
 * 但 MediaStore 里每个文件都归属写入它的那次安装：卸载重装（或系统把归属
 * 清空）后，文件还在，本 App 却看不到、也读不了。Android 11 起对别的 App
 * 放在 Download 的文件没有可申请的运行时权限，官方给的通道只有 SAF ——
 * 让用户在系统里选一次文件夹、把访问权交给 App。所以这里还有第三条路：
 * 用户授权过文件夹时，写 / 列 / 读 / 删全部走 DocumentsContract。
 *
 * 29 以上的代码全部在 {@link Scoped} 里：老系统上没有 MediaStore.Downloads
 * 这个类，只有用到时才加载它，类校验就不会在 24–28 上软失败。
 */
final class LocalBackupStore implements MethodChannel.MethodCallHandler {
    private static final String CHANNEL = "com.zhanbu.lingqianji/local_backup";
    private static final String FOLDER = "灵签记备份";
    private static final String MIME_TYPE = "application/json";
    private static final int REQUEST_STORAGE = 20253;
    private static final int REQUEST_FOLDER = 20254;

    /** 授权过的文件夹存在这里；清数据 / 卸载后系统会把授权一起收回 */
    private static final String PREFS = "local_backup";
    private static final String KEY_FOLDER_URI = "folder_tree_uri";

    private final MainActivity activity;

    /** 存储权限请求只可能有一条在等结果；留下这一条，拿到结果后回给 Dart */
    private MethodChannel.Result pendingPermission;

    /** 文件夹选择器只可能有一条在等结果 */
    private MethodChannel.Result pendingFolder;

    /** 已经解析出来的备份目录；授权变了就清掉重找 */
    private Uri cachedWorkingDir;

    LocalBackupStore(MainActivity activity) {
        this.activity = activity;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        try {
            switch (call.method) {
                case "write":
                    write((String) call.argument("name"), (byte[]) call.argument("bytes"));
                    result.success(null);
                    break;
                case "list":
                    result.success(list());
                    break;
                case "read":
                    result.success(read((String) call.argument("id")));
                    break;
                case "delete":
                    delete((String) call.argument("id"));
                    result.success(null);
                    break;
                case "folderLabel":
                    result.success(folderLabel());
                    break;
                case "hasFolderAccess":
                    result.success(hasFolderAccess());
                    break;
                case "requestFolderAccess":
                    requestFolderAccess(result);
                    break;
                case "needsStoragePermission":
                    result.success(needsStoragePermission());
                    break;
                case "requestStoragePermission":
                    requestStoragePermission(result);
                    break;
                default:
                    result.notImplemented();
                    break;
            }
        } catch (LocalBackupException e) {
            result.error("local_backup_failed", e.getMessage(), null);
        } catch (Exception e) {
            result.error("local_backup_failed", "写入备份文件失败，请稍后再试。", null);
        }
    }

    /** 读不过来、写不进去时抛这个；消息直接给用户看 */
    static final class LocalBackupException extends Exception {
        LocalBackupException(String message) {
            super(message);
        }
    }

    private static boolean scoped() {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q;
    }

    private static String relativePath() {
        return Environment.DIRECTORY_DOWNLOADS + "/" + FOLDER + "/";
    }

    /**
     * 申请读取备份目录的权限。
     *
     * Android 9 及以下按路径直写，读目录也要 READ；系统会把同一组的
     * 权限一起给，所以这里和写入一起要。
     */
    private boolean needsStoragePermission() {
        if (scoped()) return false;
        return !hasPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE)
                || !hasPermission(android.Manifest.permission.READ_EXTERNAL_STORAGE);
    }

    private boolean hasPermission(String permission) {
        return activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    private void requestStoragePermission(MethodChannel.Result result) {
        if (!needsStoragePermission()) {
            result.success(true);
            return;
        }
        // 同时只认一条：前一条还没结果时直接按拒绝处理，免得两处回调打架
        if (pendingPermission != null) {
            result.success(false);
            return;
        }
        pendingPermission = result;
        activity.requestPermissions(
                new String[]{
                        android.Manifest.permission.WRITE_EXTERNAL_STORAGE,
                        android.Manifest.permission.READ_EXTERNAL_STORAGE,
                },
                REQUEST_STORAGE);
    }

    /** MainActivity 收到权限结果时转过来 */
    void onPermissionResult(int requestCode) {
        if (requestCode != REQUEST_STORAGE) return;
        MethodChannel.Result result = pendingPermission;
        pendingPermission = null;
        if (result != null) {
            result.success(!needsStoragePermission());
        }
    }

    /**
     * 让用户在系统文件夹选择器里挑一个目录。
     *
     * 拿到的是可持久化的目录访问权：以后即使文件不归属本 App，也能列、读、
     * 删。用户取消返回 false，真正的失败才抛错。
     */
    private void requestFolderAccess(MethodChannel.Result result) {
        // 前一个选择器还开着时别叠第二个，免得回调对不上
        if (pendingFolder != null) {
            result.success(false);
            return;
        }
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION
                | Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                | Intent.FLAG_GRANT_PREFIX_URI_PERMISSION);
        // 直接从 Download 打开；系统不支持时由文件管理器自己的首页开始
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Uri initial = initialFolder();
            if (initial != null) {
                intent.putExtra(DocumentsContract.EXTRA_INITIAL_URI, initial);
            }
        }
        pendingFolder = result;
        try {
            activity.startActivityForResult(intent, REQUEST_FOLDER);
        } catch (Exception e) {
            pendingFolder = null;
            result.error("local_backup_failed", "打不开系统的文件夹选择器，请稍后再试。", null);
        }
    }

    /** MainActivity 收到文件夹选择结果时转过来 */
    void onFolderResult(int resultCode, Intent data) {
        MethodChannel.Result result = pendingFolder;
        pendingFolder = null;
        if (result == null) return;

        Uri uri = data == null ? null : data.getData();
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(false);
            return;
        }
        int flags = data.getFlags()
                & (Intent.FLAG_GRANT_READ_URI_PERMISSION
                | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
        try {
            activity.getContentResolver().takePersistableUriPermission(uri, flags);
        } catch (Exception e) {
            // 有些文件管理器不给可持久化的授权；这次能用也不算数，直接说清楚
            result.error("local_backup_failed",
                    "系统没有把这个文件夹的访问权交给应用，请换一个文件夹再试。", null);
            return;
        }
        prefs().edit().putString(KEY_FOLDER_URI, uri.toString()).apply();
        cachedWorkingDir = null;
        result.success(true);
    }

    private SharedPreferences prefs() {
        return activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    /** 授权过、而且授权还在（用户可能在系统设置里收回） */
    private boolean hasFolderAccess() {
        Uri tree = storedTree();
        if (tree == null) return false;
        for (UriPermission permission : activity.getContentResolver()
                .getPersistedUriPermissions()) {
            if (permission.getUri().equals(tree) && permission.isReadPermission()) {
                return true;
            }
        }
        return false;
    }

    private Uri storedTree() {
        String value = prefs().getString(KEY_FOLDER_URI, null);
        if (value == null || value.isEmpty()) return null;
        Uri uri = Uri.parse(value);
        if (!"content".equals(uri.getScheme())) return null;
        return uri;
    }

    private static Uri initialFolder() {
        try {
            return DocumentsContract.buildDocumentUri(
                    "com.android.externalstorage.documents",
                    "primary:" + Environment.DIRECTORY_DOWNLOADS);
        } catch (Exception e) {
            return null;
        }
    }

    private void write(String name, byte[] bytes) throws LocalBackupException {
        if (name == null || name.isEmpty() || bytes == null) {
            throw new LocalBackupException("备份文件名或内容为空。");
        }
        if (hasFolderAccess()) {
            Uri dir = tryWorkingDir();
            if (dir != null) {
                Saf.write(activity, dir, name, bytes);
                return;
            }
            // 授权的位置里建不出「灵签记备份」（有的文件管理器只给读，或者用户
            // 选的是系统下载集合的根）：照旧写进 MediaStore，下一次列表从
            // SAF 里仍然能看到这份文件
        }
        if (scoped()) {
            Scoped.write(activity, name, bytes);
        } else {
            writeLegacy(name, bytes);
        }
    }

    /** Android 9 及以下：按路径直写，需要存储权限 */
    private void writeLegacy(String name, byte[] bytes) throws LocalBackupException {
        if (needsStoragePermission()) {
            throw new LocalBackupException("需要存储权限才能把备份写进手机。");
        }
        File dir = legacyDirectory();
        if (!dir.exists() && !dir.mkdirs()) {
            throw new LocalBackupException("无法创建备份文件夹，请检查存储空间。");
        }
        File target = new File(dir, name);
        try (FileOutputStream out = new FileOutputStream(target, false)) {
            out.write(bytes);
            out.flush();
        } catch (Exception e) {
            if (target.exists()) target.delete();
            throw new LocalBackupException("写入备份文件失败，请检查存储空间。");
        }
    }

    private List<Map<String, Object>> list() throws LocalBackupException {
        if (hasFolderAccess()) {
            Uri dir = tryWorkingDir();
            if (dir != null) {
                return Saf.list(activity, dir);
            }
        }
        return scoped() ? Scoped.list(activity) : listLegacy();
    }

    private List<Map<String, Object>> listLegacy() throws LocalBackupException {
        // 没权限时 listFiles() 只会安静地给 null / 空，页面会误报「没有备份」
        if (!hasPermission(android.Manifest.permission.READ_EXTERNAL_STORAGE)) {
            throw new LocalBackupException("需要存储权限才能查看备份文件夹，请允许后重试。");
        }
        List<Map<String, Object>> result = new ArrayList<>();
        File dir = legacyDirectory();
        File[] files = dir.listFiles();
        if (files == null) return result;
        Arrays.sort(files, new Comparator<File>() {
            @Override
            public int compare(File a, File b) {
                return Long.compare(b.lastModified(), a.lastModified());
            }
        });
        for (File file : files) {
            if (!file.isFile() || !isBackupFile(file.getName())) continue;
            Map<String, Object> row = new HashMap<>();
            row.put("id", file.getAbsolutePath());
            row.put("name", file.getName());
            row.put("size", file.length());
            row.put("modified", file.lastModified());
            result.add(row);
        }
        return result;
    }

    private byte[] read(String id) throws LocalBackupException {
        if (id == null || id.isEmpty()) {
            throw new LocalBackupException("找不到这份备份。");
        }
        Uri uri = Uri.parse(id);
        if (hasFolderAccess() && !isMediaUri(uri)) {
            return Saf.read(activity, uri);
        }
        if (isMediaUri(uri) || scoped()) {
            return Scoped.read(activity, id);
        }
        File file = new File(id);
        if (!file.isFile()) {
            throw new LocalBackupException("这份备份已经不在了。");
        }
        try (InputStream in = new FileInputStream(file)) {
            return drain(in);
        } catch (Exception e) {
            throw new LocalBackupException("读取备份文件失败，请稍后再试。");
        }
    }

    private void delete(String id) throws LocalBackupException {
        if (id == null || id.isEmpty()) return;
        Uri uri = Uri.parse(id);
        if (hasFolderAccess() && !isMediaUri(uri)) {
            Saf.delete(activity, uri);
            return;
        }
        if (isMediaUri(uri) || scoped()) {
            Scoped.delete(activity, id);
            return;
        }
        File file = new File(id);
        if (file.exists() && !file.delete()) {
            throw new LocalBackupException("删除失败，请稍后再试。");
        }
    }

    /** MediaStore 的地址长这样；老系统按路径给的 id 不是 content:// */
    private static boolean isMediaUri(Uri uri) {
        return "content".equals(uri.getScheme()) && "media".equals(uri.getAuthority());
    }

    private String folderLabel() {
        if (hasFolderAccess()) {
            try {
                return Saf.label(activity, workingDir());
            } catch (LocalBackupException e) {
                // 位置只是给用户看的说明，读不到就退回固定文案
            }
        }
        return "Download/" + FOLDER;
    }

    /** 授权过的目录里真正的「灵签记备份」：用户可能选的是 Download 或它本身 */
    private Uri workingDir() throws LocalBackupException {
        Uri cached = cachedWorkingDir;
        if (cached != null) return cached;
        Uri resolved = Saf.resolveFolder(activity, storedTree());
        cachedWorkingDir = resolved;
        return resolved;
    }

    /** 解析失败时清掉缓存并给 null：调用方退回 MediaStore 那条常规路 */
    private Uri tryWorkingDir() {
        Uri cached = cachedWorkingDir;
        if (cached != null) return cached;
        try {
            return workingDir();
        } catch (LocalBackupException e) {
            cachedWorkingDir = null;
            return null;
        }
    }

    private static byte[] drain(InputStream in) throws Exception {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        int read;
        while ((read = in.read(buffer)) != -1) {
            out.write(buffer, 0, read);
        }
        return out.toByteArray();
    }

    private static File legacyDirectory() {
        return new File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                FOLDER);
    }

    /** 只认备份文件，别把用户放进同目录的 json 也一起列出来 */
    private static boolean isBackupFile(String name) {
        return name.startsWith("guanyin-") && name.endsWith(".json");
    }

    /**
     * 用户授权过的目录：进去找「灵签记备份」，没有就建一个。
     *
     * 用 SAF 的目录授权读文件，绕开 MediaStore 的归属限制：文件是谁写的
     * 都能读、能删，这正是「清除数据 / 重装后还能找回旧备份」要的。
     */
    private static final class Saf {
        private Saf() {}

        private static Uri resolveFolder(Context context, Uri tree)
                throws LocalBackupException {
            if (tree == null) {
                throw new LocalBackupException("还没有授权备份文件夹。");
            }
            ContentResolver resolver = context.getContentResolver();
            String treeId = DocumentsContract.getTreeDocumentId(tree);
            Uri root = DocumentsContract.buildDocumentUriUsingTree(tree, treeId);
            if (FOLDER.equals(displayName(resolver, root))) {
                return root;
            }

            Uri found = findChildDir(resolver, tree, treeId);
            if (found != null) return found;

            Uri created = null;
            try {
                created = DocumentsContract.createDocument(
                        resolver, root, DocumentsContract.Document.MIME_TYPE_DIR, FOLDER);
            } catch (Exception ignored) {
                // 建不出来时再找一遍：可能刚好已经存在
            }
            if (created != null) return created;
            found = findChildDir(resolver, tree, treeId);
            if (found != null) return found;
            throw new LocalBackupException("无法在授权的位置创建「灵签记备份」文件夹。");
        }

        private static Uri findChildDir(
                ContentResolver resolver, Uri tree, String parentId) {
            Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId);
            String[] projection = new String[]{
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
            };
            try (Cursor cursor = resolver.query(children, projection, null, null, null)) {
                if (cursor == null) return null;
                while (cursor.moveToNext()) {
                    if (!FOLDER.equals(cursor.getString(1))) continue;
                    if (!DocumentsContract.Document.MIME_TYPE_DIR.equals(cursor.getString(2))) {
                        continue;
                    }
                    return DocumentsContract.buildDocumentUriUsingTree(tree, cursor.getString(0));
                }
            } catch (Exception e) {
                return null;
            }
            return null;
        }

        private static String displayName(ContentResolver resolver, Uri document) {
            String[] projection = new String[]{
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            };
            try (Cursor cursor = resolver.query(document, projection, null, null, null)) {
                if (cursor != null && cursor.moveToFirst()) {
                    return cursor.getString(0);
                }
            } catch (Exception ignored) {
                // 读不到名字时交给调用方用兜底文案
            }
            return null;
        }

        /** 给用户看的目录位置：外部存储的文档 id 形如 primary:Download/灵签记备份 */
        private static String label(Context context, Uri dir) {
            try {
                String docId = DocumentsContract.getDocumentId(dir);
                if (docId.startsWith("primary:")) {
                    return docId.substring("primary:".length());
                }
                if (docId.startsWith("home:")) {
                    return docId.substring("home:".length());
                }
            } catch (Exception ignored) {
                // 落到下面的显示名
            }
            String name = displayName(context.getContentResolver(), dir);
            return (name == null || name.isEmpty()) ? FOLDER : name;
        }

        private static void write(
                Context context, Uri dir, String name, byte[] bytes)
                throws LocalBackupException {
            ContentResolver resolver = context.getContentResolver();
            // 先删同名旧文件：createDocument 遇到同名会多出一个「xxx (1).json」，
            // 而滚动备份要的正是同名覆盖
            for (Uri existing : findChildren(resolver, dir, name)) {
                try {
                    DocumentsContract.deleteDocument(resolver, existing);
                } catch (FileNotFoundException e) {
                    // 已经不在了，正好
                } catch (Exception e) {
                    throw new LocalBackupException("没能覆盖旧的备份文件，请稍后再试。");
                }
            }
            Uri document;
            try {
                document = DocumentsContract.createDocument(resolver, dir, MIME_TYPE, name);
            } catch (Exception e) {
                throw new LocalBackupException("系统没有接受这个备份文件，请检查存储空间。");
            }
            if (document == null) {
                throw new LocalBackupException("系统没有接受这个备份文件，请检查存储空间。");
            }
            try (OutputStream out = resolver.openOutputStream(document)) {
                if (out == null) {
                    throw new LocalBackupException("无法写入备份文件，请检查存储空间。");
                }
                out.write(bytes);
                out.flush();
            } catch (LocalBackupException e) {
                deleteQuietly(resolver, document);
                throw e;
            } catch (Exception e) {
                // 写到一半失败时别留下一个 0 字节的「备份」
                deleteQuietly(resolver, document);
                throw new LocalBackupException("写入备份文件失败，请检查存储空间。");
            }
        }

        /** 收拾写坏的残留；删不掉也只能算了，别把真正的错误盖掉 */
        private static void deleteQuietly(ContentResolver resolver, Uri document) {
            try {
                DocumentsContract.deleteDocument(resolver, document);
            } catch (Exception ignored) {
                // 文件可能已经不存在
            }
        }

        private static List<Map<String, Object>> list(Context context, Uri dir)
                throws LocalBackupException {
            ContentResolver resolver = context.getContentResolver();
            Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(
                    dir, DocumentsContract.getDocumentId(dir));
            String[] projection = new String[]{
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_SIZE,
                    DocumentsContract.Document.COLUMN_LAST_MODIFIED,
            };
            List<Map<String, Object>> result = new ArrayList<>();
            try (Cursor cursor = resolver.query(children, projection, null, null, null)) {
                if (cursor == null) return result;
                while (cursor.moveToNext()) {
                    String name = cursor.getString(1);
                    if (name == null || !isBackupFile(name)) continue;
                    Uri document = DocumentsContract.buildDocumentUriUsingTree(
                            dir, cursor.getString(0));
                    Map<String, Object> row = new HashMap<>();
                    row.put("id", document.toString());
                    row.put("name", name);
                    row.put("size", cursor.isNull(2) ? null : cursor.getLong(2));
                    row.put("modified", cursor.isNull(3) ? null : cursor.getLong(3));
                    result.add(row);
                }
            } catch (Exception e) {
                throw new LocalBackupException("读取本机备份列表失败，请重试。");
            }
            result.sort((Map<String, Object> a, Map<String, Object> b) -> {
                long left = a.get("modified") instanceof Number
                        ? ((Number) a.get("modified")).longValue() : 0L;
                long right = b.get("modified") instanceof Number
                        ? ((Number) b.get("modified")).longValue() : 0L;
                return Long.compare(right, left);
            });
            return result;
        }

        private static byte[] read(Context context, Uri document)
                throws LocalBackupException {
            try (InputStream in = context.getContentResolver().openInputStream(document)) {
                if (in == null) {
                    throw new LocalBackupException("这份备份已经不在了。");
                }
                return drain(in);
            } catch (LocalBackupException e) {
                throw e;
            } catch (Exception e) {
                throw new LocalBackupException("读取备份文件失败，请稍后再试。");
            }
        }

        private static void delete(Context context, Uri document)
                throws LocalBackupException {
            try {
                if (!DocumentsContract.deleteDocument(context.getContentResolver(), document)) {
                    throw new LocalBackupException("这份备份已经不在了。");
                }
            } catch (LocalBackupException e) {
                throw e;
            } catch (Exception e) {
                throw new LocalBackupException("删除失败，请稍后再试。");
            }
        }

        /** 目录里所有同名文件；覆盖写之前要逐个删掉 */
        private static List<Uri> findChildren(
                ContentResolver resolver, Uri dir, String name) {
            List<Uri> result = new ArrayList<>();
            Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(
                    dir, DocumentsContract.getDocumentId(dir));
            String[] projection = new String[]{
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            };
            try (Cursor cursor = resolver.query(children, projection, null, null, null)) {
                if (cursor == null) return result;
                while (cursor.moveToNext()) {
                    if (!name.equals(cursor.getString(1))) continue;
                    result.add(DocumentsContract.buildDocumentUriUsingTree(
                            dir, cursor.getString(0)));
                }
            } catch (Exception ignored) {
                // 找不到就当没有同名文件
            }
            return result;
        }
    }

    /**
     * Android 10 及以上的 MediaStore 实现。
     *
     * 单独一层是为了让 28 以下的系统不去解析 MediaStore.Downloads：
     * 那个类在旧系统上不存在，混在同一个类里校验整类时会报软错误。
     */
    private static final class Scoped {
        private Scoped() {}

        private static Uri collection() {
            return MediaStore.Downloads.getContentUri(
                    MediaStore.VOLUME_EXTERNAL_PRIMARY);
        }

        private static void write(Context context, String name, byte[] bytes)
                throws LocalBackupException {
            ContentResolver resolver = context.getContentResolver();
            Uri collection = collection();
            String relative = relativePath();

            // 先删同名旧文件：直接插同名会变成「xxx (1).json」，
            // 而滚动备份要的正是同名覆盖
            String selection = MediaStore.MediaColumns.DISPLAY_NAME + "=? AND "
                    + MediaStore.MediaColumns.RELATIVE_PATH + "=?";
            try (Cursor cursor = resolver.query(
                    collection,
                    new String[]{MediaStore.MediaColumns._ID},
                    selection, new String[]{name, relative}, null)) {
                if (cursor != null) {
                    while (cursor.moveToNext()) {
                        resolver.delete(
                                ContentUris.withAppendedId(collection, cursor.getLong(0)),
                                null, null);
                    }
                }
            }

            ContentValues values = new ContentValues();
            values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
            values.put(MediaStore.MediaColumns.MIME_TYPE, MIME_TYPE);
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, relative);
            values.put(MediaStore.MediaColumns.IS_PENDING, 1);

            Uri uri = resolver.insert(collection, values);
            if (uri == null) {
                throw new LocalBackupException("系统没有接受这个备份文件，请检查存储空间。");
            }
            try {
                try (OutputStream out = resolver.openOutputStream(uri)) {
                    if (out == null) {
                        throw new LocalBackupException("无法写入备份文件，请检查存储空间。");
                    }
                    out.write(bytes);
                    out.flush();
                }
                ContentValues done = new ContentValues();
                done.put(MediaStore.MediaColumns.IS_PENDING, 0);
                resolver.update(uri, done, null, null);
            } catch (LocalBackupException e) {
                resolver.delete(uri, null, null);
                throw e;
            } catch (Exception e) {
                // 写到一半失败时别留下一个 0 字节的「备份」
                resolver.delete(uri, null, null);
                throw new LocalBackupException("写入备份文件失败，请检查存储空间。");
            }
        }

        private static List<Map<String, Object>> list(Context context)
                throws LocalBackupException {
            ContentResolver resolver = context.getContentResolver();
            Uri collection = collection();
            String[] projection = new String[]{
                    MediaStore.MediaColumns._ID,
                    MediaStore.MediaColumns.DISPLAY_NAME,
                    MediaStore.MediaColumns.SIZE,
                    MediaStore.MediaColumns.DATE_MODIFIED,
            };
            List<Map<String, Object>> result = new ArrayList<>();
            try (Cursor cursor = resolver.query(
                    collection, projection,
                    MediaStore.MediaColumns.RELATIVE_PATH + "=?",
                    new String[]{relativePath()},
                    MediaStore.MediaColumns.DATE_MODIFIED + " DESC")) {
                if (cursor == null) return result;
                while (cursor.moveToNext()) {
                    String name = cursor.getString(1);
                    if (name == null || !isBackupFile(name)) continue;
                    Map<String, Object> row = new HashMap<>();
                    row.put("id", ContentUris.withAppendedId(collection, cursor.getLong(0))
                            .toString());
                    row.put("name", name);
                    row.put("size", cursor.isNull(2) ? null : cursor.getLong(2));
                    // MediaStore 的 DATE_MODIFIED 是秒，不是毫秒
                    row.put("modified", cursor.isNull(3) ? null : cursor.getLong(3) * 1000L);
                    result.add(row);
                }
            }
            return result;
        }

        private static byte[] read(Context context, String id) throws LocalBackupException {
            Uri uri = Uri.parse(id);
            if (!"content".equals(uri.getScheme())) {
                throw new LocalBackupException("找不到这份备份。");
            }
            try (InputStream in = context.getContentResolver().openInputStream(uri)) {
                if (in == null) {
                    throw new LocalBackupException("这份备份已经不在了。");
                }
                return drain(in);
            } catch (LocalBackupException e) {
                throw e;
            } catch (Exception e) {
                throw new LocalBackupException("读取备份文件失败，请稍后再试。");
            }
        }

        private static void delete(Context context, String id) throws LocalBackupException {
            Uri uri = Uri.parse(id);
            // 只删 MediaStore 里的备份行，别的手滑传进来的地址一律不碰
            if (!"content".equals(uri.getScheme())) return;
            int removed = context.getContentResolver().delete(uri, null, null);
            if (removed <= 0) {
                throw new LocalBackupException("这份备份已经不在了。");
            }
        }
    }
}

// 把 download.html 发布到公开下载仓库的 GitHub Pages。
//
//   node tool/download-page/publish.js
//
// Pages 只从仓库分支读文件，所以「改源码」和「生效」之间必须走一次提交。
// 这个脚本用 gh 的凭据发 Contents API，不克隆仓库、不需要 token 环境变量。
// 需要 gh 已登录 LearningMoreLife（它有 lingkeji 的写权限）。
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const REPO = 'LearningMoreLife/lingkeji';
const OWNER = REPO.split('/')[0];
const TARGET = 'index.html';
const PAGES_URL = 'https://learningmorelife.github.io/lingkeji/';

const pagePath = path.join(__dirname, 'download.html');

function gh(args, input) {
  return execFileSync('gh', args, {
    input,
    encoding: 'utf8',
    stdio: ['pipe', 'pipe', 'pipe'],
  }).trim();
}

// 用 gh 的凭据而不是自己读 token：不用管 token 存在哪、会不会过期
const login = gh(['api', 'user', '-q', '.login']);
if (login !== OWNER) {
  console.error(`gh 当前账号是 ${login}，需要切到 ${OWNER}：gh auth switch --user ${OWNER}`);
  process.exit(1);
}

const page = fs.readFileSync(pagePath);
let sha = null;
try {
  sha = gh(['api', `repos/${REPO}/contents/${TARGET}`, '-q', '.sha']);
} catch (error) {
  const output = String(error.stderr || '');
  if (!/HTTP 404/.test(output)) {
    console.error(`读远端 ${TARGET} 失败：${output.trim() || error.message}`);
    process.exit(1);
  }
}

const body = JSON.stringify({
  message: sha
    ? '下载页：同步 tool/download-page/download.html'
    : '下载页：扫码进入的落地页（版本信息从 latest.json 现取）',
  content: page.toString('base64'),
  branch: 'main',
  ...(sha ? { sha } : {}),
});

const result = JSON.parse(gh(
  ['api', '-X', 'PUT', `repos/${REPO}/contents/${TARGET}`, '--input', '-'],
  body,
));

console.log(`${sha ? '已更新' : '已创建'} ${TARGET}  ${result.content.size} 字节`);
console.log(`commit ${result.commit.sha.slice(0, 8)}`);
console.log(`Pages 重建通常一分钟内完成，稍后打开：${PAGES_URL}`);

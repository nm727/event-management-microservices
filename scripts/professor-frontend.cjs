// Production Angular + same-origin Gateway proxy; no npm install or dev compiler.
const http = require('node:http'), fs = require('node:fs'), path = require('node:path');
const root = fs.realpathSync(path.resolve(__dirname, '../frontend/dist/events-management-frontend/browser'));
const types = {'.html':'text/html; charset=utf-8','.js':'text/javascript','.css':'text/css','.json':'application/json','.svg':'image/svg+xml','.png':'image/png','.ico':'image/x-icon','.woff2':'font/woff2'};
const server = http.createServer((req,res)=>{
  let pathname;
  try { pathname=decodeURIComponent(new URL(req.url,'http://localhost').pathname); } catch {res.writeHead(400).end();return;}
  if(pathname==='/__professor/health'){res.setHeader('Content-Type','application/json');res.end(JSON.stringify({status:'UP',server:'professor-production'}));return;}
  if(pathname==='/api'||pathname.startsWith('/api/')){
    const upstream=http.request({hostname:'127.0.0.1',port:8080,path:req.url,method:req.method,headers:{...req.headers,host:'127.0.0.1:8080'}},r=>{res.writeHead(r.statusCode,r.headers);r.pipe(res);});
    upstream.setTimeout(20000,()=>upstream.destroy(new Error('Gateway timeout')));
    upstream.on('error',()=>{if(!res.headersSent){res.writeHead(502,{'Content-Type':'application/json'});res.end('{"message":"Gateway unavailable"}');}else res.destroy();});
    req.on('aborted',()=>upstream.destroy());req.pipe(upstream);return;
  }
  if(!['GET','HEAD'].includes(req.method)){res.writeHead(405).end();return;}
  let file=path.resolve(root,'.'+pathname);
  if(!file.startsWith(root+path.sep)&&file!==root){res.writeHead(403).end();return;}
  if(!fs.existsSync(file)||fs.statSync(file).isDirectory()){
    if(path.extname(pathname)){res.writeHead(404).end();return;}
    file=path.join(root,'index.html');
  }
  if(!fs.realpathSync(file).startsWith(root+path.sep)){res.writeHead(403).end();return;}
  res.setHeader('Content-Type',types[path.extname(file)]||'application/octet-stream');
  res.setHeader('Cache-Control','no-cache');res.setHeader('X-Content-Type-Options','nosniff');
  if(req.method==='HEAD'){res.end();return;}fs.createReadStream(file).on('error',()=>res.destroy()).pipe(res);
});
server.listen(4200,'127.0.0.1',()=>console.log('Professor production frontend: http://127.0.0.1:4200'));
process.on('SIGTERM',()=>server.close());process.on('SIGINT',()=>server.close());

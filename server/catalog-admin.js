import express from 'express';
import http from 'node:http';
import { installCatalog } from './catalog.js';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRemoteJWKSet, jwtVerify } from 'jose';
import { publish } from './publish-catalog.js';

const base = dirname(fileURLToPath(import.meta.url));
const directory = process.env.CATALOG_DIR;
const issuer = process.env.CF_ACCESS_TEAM_DOMAIN;
const audience = process.env.CF_ACCESS_AUD;
const email = process.env.PUBLISHER_EMAIL?.trim().toLowerCase();
if (!directory || !issuer?.startsWith('https://') || !audience || !email) throw Error('Missing publisher configuration');
const jwks = createRemoteJWKSet(new URL('/cdn-cgi/access/certs', issuer));
const origin = 'https://wwp.pulshealth.com';
const app = express();
app.disable('x-powered-by');
app.get('/healthz', (_req,res) => res.json({ok:true}));
app.get('/.well-known/apple-app-site-association', (_req,res) => {
  if (!process.env.APPLE_APP_ID) return res.sendStatus(503);
  res.json({applinks:{details:[{appIDs:[process.env.APPLE_APP_ID], components:[
    {'/':'/w/*/workout.json',exclude:true},{'/':'/w/*'},{'/':'/c/*'}]}]}});
});
installCatalog(app);
const studio = join(base,'../catalog/studio');
const studioPage = (_req,res) => res.set('Cache-Control','no-cache').sendFile(join(studio,'index.html'));
app.get('/',studioPage);
app.get('/share-icon.png', (_req,res)=>res.sendFile(join(base,'../App/Assets.xcassets/AppIcon.appiconset/AppIcon.png')));
app.get('/studio/rules.js',(_req,res)=>res.sendFile(join(base,'workout-rules.js')));
app.use('/studio',express.static(studio,{index:false}));
// Forward only individual workout sharing routes to their existing snapshot store.
app.use((req,res,next) => {
  const read = ['GET','HEAD'].includes(req.method) && (/^\/w\/[A-Za-z0-9_-]{43}(?:\/(?:workout\.json|download\/workout\.json|preview-v2\.png))?$/.test(req.path) || ['/share-logo.png','/share-icon.png'].includes(req.path));
  if (!read && !(req.method==='POST' && req.path==='/shares')) return next();
  const headers = {host:'wwp.pulshealth.com','x-forwarded-for':req.get('cf-connecting-ip') || req.socket.remoteAddress};
  for(const name of ['content-type','content-length','if-none-match']) if(req.get(name)) headers[name]=req.get(name);
  const upstream=http.request({hostname:'watch-workout-pro-connector-1',port:3000,path:req.path,method:req.method,headers},incoming=>{
    res.writeHead(incoming.statusCode,incoming.headers);incoming.pipe(res);
  });
  upstream.on('error',()=> { if(!res.headersSent) res.sendStatus(502); else res.destroy(); });
  req.pipe(upstream);
});
app.use('/publisher', async (req,res,next) => {
  res.set({'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer',
    'Content-Security-Policy':"default-src 'none'; script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval'; worker-src 'self' blob:; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"});
  try {
    const token = req.get('Cf-Access-Jwt-Assertion');
    if (!token) return res.sendStatus(403);
    const {payload} = await jwtVerify(token,jwks,{issuer,audience,algorithms:['RS256'],requiredClaims:['exp','email']});
    if (payload.email?.toLowerCase() !== email) return res.sendStatus(403);
  } catch { return res.sendStatus(403); }
  next();
});
const revision = () => JSON.parse(readFileSync(join(directory,'index.json'),'utf8')).revision;
app.get('/publisher',studioPage);
app.get('/publisher/advanced', (_req,res) => res.sendFile(join(base,'../catalog/publisher.html')));
app.get('/publisher/api/edition', (_req,res) => {
  const hash = revision();
  res.json({revision:hash,catalog:JSON.parse(readFileSync(join(directory,hash,'catalog.json'),'utf8'))});
});
app.post('/publisher/api/publish', (req,res,next) => {
  if (req.get('origin') !== origin || !req.is('application/json')) return res.sendStatus(403);
  next();
},express.json({limit:'4mb'}),(req,res) => {
  if (req.get('If-Match') !== revision()) return res.status(409).send('The live edition changed. Download your draft, then reload and review.');
  try { res.json({revision:publish(req.body,directory)}); }
  catch(e){res.status(422).send('Could not publish: '+e.message);}
});
app.listen(Number(process.env.PORT || 3000),'0.0.0.0');

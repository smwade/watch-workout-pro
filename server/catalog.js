import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export function installCatalog(app) {
  const bundled = fileURLToPath(new URL('./catalog-public', import.meta.url));
  const live = resolve(process.env.CATALOG_DIR || resolve(process.env.DATA_DIR || './data','catalog'));
  const current = () => existsSync(resolve(live,'index.json')) ? live : bundled;
  app.get('/catalog/index.json', (_req,res) => {
    res.set('Cache-Control','public, max-age=300').sendFile('index.json',{root:current(),maxAge:'5m'});
  });
  app.get('/catalog/:revision/catalog.json',(req,res) => {
    if (!/^[a-f0-9]{64}$/.test(req.params.revision)) return res.sendStatus(404);
    const root = existsSync(resolve(live,req.params.revision,'catalog.json')) ? live : bundled;
    res.set('Cache-Control','public, max-age=31536000, immutable').sendFile(req.params.revision+'/catalog.json',{root,maxAge:'1y',immutable:true});
  });
  app.get('/c/:id',(req,res) => {
    if (!/^[a-f0-9-]{36}$/i.test(req.params.id)) return res.sendStatus(404);
    const root = current();
    const {revision} = JSON.parse(readFileSync(resolve(root,'index.json'),'utf8'));
    const path=resolve(root,revision,req.params.id.toUpperCase()+'.html');
    if (!existsSync(path)) return res.sendStatus(404);
    const body=readFileSync(path,'utf8').replace('</main>', '<p><a href="/#pack/'+req.params.id.toUpperCase()+'">Browse and customize in the workout studio</a></p></main>');
    res.set('Cache-Control','public, max-age=300').type('html').send(body);
  });
}

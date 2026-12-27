// Rebuilds the screenshots and the Play banner (not the icon). Needs Chrome. Run: node store-assets/source/render.mjs [part of a path, to make only those]
import {createRequire} from 'module';import {fileURLToPath,pathToFileURL} from 'url';import path from 'path';
const src=path.dirname(fileURLToPath(import.meta.url));
// Playwright comes from the website repo, checked out next to this one.
const require=createRequire(path.resolve(src,'../../../Emerald-Summit-Website/package.json'));
const {chromium}=require('playwright');
const out=path.dirname(src),page0=pathToFileURL(path.join(src,'mockup.html')).href;
const phone=['explore','day','disc-novasphere','pass'],wide=['explore','day','disc-novasphere','calendar'];
const names={explore:'1-explore',day:'2-my-day','disc-novasphere':'3-pick-a-track',pass:'4-check-in',calendar:'4-calendar'};
const jobs=[];
for(const [form,dir,w,h,shots] of [['iphone','apple/iphone-1320x2868',1320,2868,phone],['ipad','apple/ipad-2064x2752',2064,2752,wide],['android','google-play/phone-1080x1920',1080,1920,phone],['tablet','google-play/tablet-1440x2560',1440,2560,wide]])
 for(const s of shots)jobs.push([`?form=${form}&shot=${s}`,`${dir}/${names[s]}.png`,w,h]);
// Apple's required medium iPhone size: the same design, drawn smaller.
for(const s of phone)jobs.push([`?form=iphone&shot=${s}`,`apple/iphone-1206x2622/${names[s]}.png`,1320,2870,1206/1320]);
jobs.push(['?form=feature','google-play/feature-graphic-1024x500.png',1024,500]);
if(process.argv[2])jobs.splice(0,jobs.length,...jobs.filter(j=>j[1].includes(process.argv[2])));
const b=await chromium.launch({channel:'chrome'});
const work=async()=>{for(let j;j=jobs.shift();){const p=await b.newPage({viewport:{width:j[2],height:j[3]},deviceScaleFactor:j[4]??1});await p.goto(page0+j[0],{waitUntil:'load'});
 await p.evaluate(async()=>{await document.fonts.load('900 50px Satoshi');await document.fonts.ready;await Promise.all([...document.images].map(i=>i.decode()));if(!document.fonts.check('900 50px Satoshi'))throw Error('font missing')});
 await p.screenshot({path:path.join(out,j[1])});await p.close()}};
await Promise.all([1,2,3,4].map(work));await b.close();

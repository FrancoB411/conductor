// The landing hero's motion (conductor#46), as the live site runs it: dendral/conductor-landing-site
// public/hero-motion.js (commit f95bc3b). It draws on the canvases of the hero and sets data-live on the hero once its
// first frame is drawn. hero-choice.js (conductor#387) picks the motion or the still picture of its first frame before
// the page fades in: the motion marks a failure with data-failed, and it stops for good once the scene holds
// data-still. It stops under reduced motion. Changes: it is an ES module that imports the lens pass, so app.js bundles
// it and the design test/visual/designs/landing.html loads the same file; and the start page (conductor#363) runs the
// same motion as its background through the hook HeroMotion, which makes the choice and starts the motion at each
// mount, also after a live navigation, and stops it when LiveView removes the page. The graphite look comes from the
// nearest element of class graphite. On a page with no hero it does nothing.
import { createAnamorphicLens } from "./anamorphic-lens.js";
import { chooseHero } from "./hero-choice.js";

// The landing page has no LiveView: the motion starts when the script loads. A hero of a hook starts on its mount.
const sculpture = document.querySelector('canvas[data-motion]');
if (sculpture && !sculpture.closest('[phx-hook]')) runSculpture(sculpture);

// The hook of a hero in a LiveView page (ScreenComponents.hero_scene/1 with `hook`).
export const HeroMotion = {
  mounted() {
    // On a load of the start page ready.js made the choice already; after a live navigation the hook makes it, and the
    // scene fades in once the chosen hero is ready (landing.css). The state lives on the inner .study-scene.
    const scene = this.el.querySelector('.study-scene');
    if (scene) chooseHero(scene);
    const canvas = this.el.querySelector('canvas[data-motion]');
    this.stop = canvas ? runSculpture(canvas) : null;
  },
  destroyed() {
    this.stop?.();
  },
};

// Runs the motion on `canvas`; it returns the function that stops it.
function runSculpture(canvas) {
  const scene = canvas.parentElement;
  const ctx = canvas.getContext('2d');
  if (!ctx) {
    scene.dataset.failed = '';
    return () => {};
  }
  // The still picture shows instead (hero-choice.js): no frame is drawn any more.
  const still = () => scene.hasAttribute('data-still');
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const variant = canvas.dataset.motion;
  const graphite = Boolean(canvas.closest('.graphite'));
  const lensCanvas = graphite && canvas.parentElement.querySelector('.lens-pass');
  const paintLens = lensCanvas && createAnamorphicLens(lensCanvas);
  const bloomCanvas = variant === 'threshold' ? document.createElement('canvas') : null;
  const bloom = bloomCanvas?.getContext('2d');
  const fringeCanvas = graphite ? document.createElement('canvas') : null;
  const fringeContext = fringeCanvas?.getContext('2d');
  let frame = 0;
  let visible = true;
  let lastTime = 0;
  let elapsed = 0;
  let width = 0;
  let height = 0;
  let unit = 0;
  let t = 0;
  let faces = [];

  const rotate = (a,b,angle) => [a*Math.cos(angle)-b*Math.sin(angle), a*Math.sin(angle)+b*Math.cos(angle)];
  function turn([x,y,z], pitch, yaw, roll) {
    [y,z] = rotate(y,z,pitch);
    [x,z] = rotate(x,z,yaw);
    [x,y] = rotate(x,y,roll);
    return [x,y,z];
  }
  function project([x,y,z]) {
    const depth = 5.9 / (5.9-z);
    return [width*.5+x*unit*depth, height*.5-y*unit*depth];
  }
  function face(vertices, hue, tone, opacity = 1, bevel = false) {
    faces.push({vertices,hue,tone,opacity,bevel,depth:vertices.reduce((sum,v)=>sum+v[2],0)/vertices.length});
  }
  function light(x,y,r,color) {
    const glow = ctx.createRadialGradient(x,y,0,x,y,r);
    glow.addColorStop(0,color);
    glow.addColorStop(1,'transparent');
    ctx.fillStyle = glow;
    ctx.fillRect(x-r,y-r,r*2,r*2);
  }
  function drawFace({vertices,hue,tone,opacity}) {
    if (graphite) hue = 213;
    const shape = vertices.map(project);
    const [a,b,c] = vertices;
    const u = b.map((n,i)=>n-a[i]);
    const v = c.map((n,i)=>n-a[i]);
    const nx=u[1]*v[2]-u[2]*v[1], ny=u[2]*v[0]-u[0]*v[2], nz=u[0]*v[1]-u[1]*v[0];
    const norm = Math.hypot(nx,ny,nz) || 1;
    const angle = t*.38;
    const lit = Math.abs((nx*(.47+.42*Math.sin(angle))+ny*.5+nz*.68)/norm);
    const spec = Math.pow(Math.min(1,lit),5);
    const brightness = variant === 'threshold'
      ? Math.min(42,tone*.53+lit*15+spec*11)
      : Math.min(82,tone+lit*31+spec*30);
    const cardFace = vertices.length === 8;
    const end = cardFace ? 4 : 2;
    const grad = ctx.createLinearGradient(...shape[0],...shape[end]);
    const stop = cardFace ? .54 : .48+.25*Math.sin(t*.53+a[0]*.85+a[2]*.36);
    grad.addColorStop(0,`hsl(${hue} ${graphite ? 12 : 29}% ${brightness*.45}% / ${opacity})`);
    const center = variant === 'threshold' ? brightness+4 :
      (cardFace ? Math.min(58,brightness*.68+12) : Math.min(97,brightness+17));
    grad.addColorStop(stop,`hsl(${hue+(graphite ? 0 : 10)} ${graphite ? 18 : 55}% ${center}% / ${opacity})`);
    grad.addColorStop(1,`hsl(${hue} ${graphite ? 13 : 35}% ${brightness*.60}% / ${opacity})`);
    ctx.beginPath();
    shape.forEach(([x,y],i) => i ? ctx.lineTo(x,y) : ctx.moveTo(x,y));
    ctx.closePath();
    ctx.fillStyle = grad;
    ctx.fill();
    if (variant !== 'threshold') {
      ctx.strokeStyle = `hsl(${hue+10} 83% 87% / ${.18+spec*.47})`;
      ctx.lineWidth = Math.max(.65,unit*.0055);
      ctx.stroke();
    }
  }

  function fanfold() {
    const pitch = -.20 + .17*Math.sin(t*.38);
    const yaw = -.22 + .32*Math.sin(t*.43);
    const opening = .87 + .16*Math.sin(t*.63);
    for (const direction of [1,-1]) {
      for (let i=0;i<20;i++) {
        const f = i/19;
        const theta = .72 + (f-.5)*opening + (direction<0 ? Math.PI+.28 : 0);
        const length = (direction>0 ? 2.3 : 1.47) * (.88+.12*Math.sin(f*Math.PI));
        const wave = Math.sin(t*.77+i*.12)*.16;
        const points = [[.05,0,.05],[length,-.06,.32-f*.58],[length+.06,.13,.46-f*.59],[.23,.11,.19]];
        const blade = points.map(([x,y,z])=>{
          const [px,py] = rotate(x,y,theta);
          return turn([px,py,(f-.5)*.46+z+wave*x],pitch,yaw,-.06);
        });
        face(blade, 246+f*18, 16+9*Math.sin(f*2.6));
        face([blade[0],blade[1],blade[1].map((v,j)=>j===2?v-.045:v),blade[0].map((v,j)=>j===2?v-.045:v)],255,32);
      }
    }
    light(width*.49,height*.53,unit*2.25,'#8729ff60');
    light(width*.50,height*.49,unit*.61,'#ca7bff5d');
  }

  function cards(camera, macro = false, motionTime = t) {
    const gap = .26 + .10*Math.sin(motionTime*.62);
    for (let i=0;i<9;i++) {
      const n = i-4;
      const twist = n*(.10+.12*Math.sin(motionTime*.46));
      const bevel = .14;
      const ring = [[-1.6,-1+bevel],[-1.6+bevel,-1],[1.6-bevel,-1],[1.6,-1+bevel],
        [1.6,1-bevel],[1.6-bevel,1],[-1.6+bevel,1],[-1.6,1-bevel]];
      const layer = (lip, inset = 1) => ring.map(([a,b])=>{
        const [x,z]=rotate(a*inset,b*inset,twist);
        const [tx,ty,tz] = turn([x+n*.14,n*gap+lip,z],camera.pitch,camera.yaw,camera.roll);
        return [tx+camera.x,ty+camera.y,tz];
      });
      const top = layer(.050,.973), rim = layer(.012), bottom = layer(-.035);
      face(top,258+i*3,13+i, macro ? .83 : .72);
      for(let k=0;k<top.length;k++){
        const next=(k+1)%top.length;
        face([top[k],top[next],rim[next],rim[k]], 276-i, 26, .95, true);
        face([rim[k],rim[next],bottom[next],bottom[k]], 276-i, 22, .92);
      }
    }
  }

  function prism() {
    light(width*.56,height*.52,unit*2.4,'#592ad16e');
    light(width*.68,height*.29,unit*1.25,'#b567f45e');
    cards({pitch:-.45+.12*Math.sin(t*.46),yaw:.48+.19*Math.sin(t*.34),roll:.39,x:0,y:0});
  }

  const shots = [
    {pitch:-1.29,yaw:.21,roll:.50,x:.77,y:-.53,zoom:.60,duration:12,pacing:.72,light:[2.55,.96,-5.4],power:12.5,tint:[173,131,255]},
    {pitch:-.08,yaw:.63,roll:-.31,x:-.32,y:-.33,zoom:.70,duration:10,pacing:.85,light:[-2.5,.65,-5.7],power:13,tint:[142,156,255]},
    {pitch:-.53,yaw:.44,roll:.43,x:.74,y:.16,zoom:.63,duration:14,pacing:.45,light:[2.4,-1.13,-5.2],power:13,tint:[221,137,255]},
  ];
  const loopLength = shots.reduce((sum,shot)=>sum+shot.duration,0);
  let kickLight;
  const cameraEye = [0,0,5.9];
  const subtract = (p,q)=>p.map((v,i)=>v-q[i]);
  const normalize = (v)=>{
    const length = Math.hypot(...v) || 1;
    return v.map(n=>n/length);
  };
  const dot = (p,q)=>p.reduce((sum,v,i)=>sum+v*q[i],0);

  function offScreenLight(position) {
    const [x,y] = project(position);
    const outside = Math.max(Math.abs(2*x/width-1),Math.abs(2*y/height-1));
    const clearance = Math.max(1,1.10/outside);
    return [position[0]*clearance,position[1]*clearance,position[2]];
  }

  function threshold() {
    let beat = t % loopLength;
    const shot = shots.find(candidate => {
      if (beat < candidate.duration) return true;
      beat -= candidate.duration;
      return false;
    });
    const drift = (beat/shot.duration)*shot.pacing;
    unit = Math.min(width,height*1.35)*(shot.zoom+.05*drift);
    const cut = t < shots[0].duration ? 1 : Math.min(1,beat/.45);
    const fadeOut = Math.min(1,(shot.duration-beat)/.45);
    ctx.globalAlpha = cut*fadeOut;
    const tint = graphite ? [186,204,222] : shot.tint;
    const scan = paintLens ? (beat/shot.duration-.52)*2.4 : 0;
    const position = graphite ? offScreenLight([shot.light[0],shot.light[1]+scan*.7,shot.light[2]]) : shot.light;
    const aim = normalize(subtract([cameraEye[0],cameraEye[1]+scan,cameraEye[2]],position));
    kickLight = {position,aim,tint,power:shot.power};
    if (!graphite) {
      light(width*.73,height*.69,unit,'#8042eb2c');
      light(width*.22,height*.24,unit*.9,'#4942aa22');
    }
    cards({
      pitch:shot.pitch+.11*drift, yaw:shot.yaw-.11*drift,
      roll:shot.roll+.06*drift, x:shot.x-.23*drift, y:shot.y+.12*drift,
    },true,t*.29);
  }

  function drawBevelLighting(face) {
    const [a,b,c,d] = face.vertices;
    const u = subtract(c,a), v = subtract(b,a);
    const normal = normalize([v[1]*u[2]-v[2]*u[1],v[2]*u[0]-v[0]*u[2],v[0]*u[1]-v[1]*u[0]]);
    const [start,end,endRim,startRim] = face.vertices.map(project);
    if (Math.hypot(end[0]-start[0],end[1]-start[1]) < 2) return;
    const gradient = ctx.createLinearGradient(...start,...end);
    const bloomGradient = bloom?.createLinearGradient(...start,...end);
    const dispersion = fringeContext ? [
      {color:'59,155,255',outer:0,inner:.18},
      {color:'102,241,135',outer:.18,inner:.34},
      {color:'255,80,92',outer:1,inner:.79},
    ].map(channel => ({...channel,ramp:fringeContext.createLinearGradient(...start,...end)})) : [];
    let peak = 0;
    let bloomPeak = 0;
    for (let i=0;i<=12;i++) {
      const s=i/12;
      const point=a.map((n,j)=>(n+d[j])*.5*(1-s)+(b[j]+c[j])*.5*s);
      const view=normalize(subtract(cameraEye,point));
      const toLight=subtract(kickLight.position,point);
      const incoming=normalize(toLight).map(value=>-value);
      const beam=Math.pow(Math.max(0,dot(kickLight.aim,incoming)),28);
      const through=Math.pow(Math.max(0,dot(incoming,view)),4);
      const grazing=Math.pow(Math.max(0,1-Math.abs(dot(normal,view))),1.35);
      const incidence=Math.abs(dot(normal,incoming));
      const attenuation = kickLight.power*beam/(1+.018*dot(toLight,toLight));
      const reflected = incoming.map((component,j)=>component-2*dot(incoming,normal)*normal[j]);
      const specular = graphite ? Math.pow(Math.max(0,dot(reflected,view)),26)*incidence : 0;
      const glint = attenuation*specular;
      const energy=attenuation*through*(.22+.78*grazing)*(.45+.55*incidence)+glint*2.6;
      const strength=1-Math.exp(-energy);
      peak=Math.max(peak,strength);
      const white=Math.min(1,Math.max(0,(strength-.55)/.31));
      const color=kickLight.tint.map(channel=>Math.round(channel+(255-channel)*white));
      gradient.addColorStop(s,`rgba(${color.join(',')},${strength})`);
      const rimBloom = Math.pow(Math.max(0,(strength-.72)/.28),1.5);
      const glintBloom = 1-Math.exp(-Math.max(0,glint-.016)*12);
      const bloomAmount = Math.max(rimBloom,glintBloom);
      bloomPeak=Math.max(bloomPeak,bloomAmount);
      bloomGradient?.addColorStop(s,`rgba(${kickLight.tint.join(',')},${bloomAmount})`);
      if (dispersion.length) {
        const fringe = Math.max(0,(strength-.49)/.51)*(.46+.24*grazing);
        for (const {color,ramp} of dispersion) ramp.addColorStop(s,`rgba(${color},${fringe})`);
      }
    }
    if (peak < .035) return;
    const bevel = new Path2D();
    bevel.moveTo(...start);
    bevel.lineTo(...end);
    bevel.lineTo(...endRim);
    bevel.lineTo(...startRim);
    bevel.closePath();
    ctx.fillStyle=gradient;
    ctx.fill(bevel);
    if (peak > .49 && dispersion.length) {
      const across = (top,rim,fraction)=>top.map((value,i)=>value+(rim[i]-value)*fraction);
      dispersion.forEach(({ramp,outer,inner,color}) => {
        const band = new Path2D();
        band.moveTo(...across(start,startRim,outer));
        band.lineTo(...across(end,endRim,outer));
        band.lineTo(...across(end,endRim,inner));
        band.lineTo(...across(start,startRim,inner));
        band.closePath();
        fringeContext.shadowColor=`rgba(${color},.68)`;
        fringeContext.shadowBlur=Math.min(10,width*.011);
        fringeContext.fillStyle=ramp;
        fringeContext.fill(band);
      });
    }
    if (bloom && bloomPeak > .01) {
      bloom.fillStyle=bloomGradient;
      bloom.fill(bevel);
    }
  }

  const model = {fanfold, prism, threshold}[variant];
  if (!model) return;
  function compositeFringe(dpr) {
    fringeContext.save();
    fringeContext.globalCompositeOperation='destination-in';
    fringeContext.shadowBlur=0;
    fringeContext.translate(width/2,height/2);
    fringeContext.scale(width/2,height/2);
    const mask=fringeContext.createRadialGradient(0,0,0,0,0,1.4143);
    mask.addColorStop(0,'#0000');
    mask.addColorStop(.55,'#0000');
    mask.addColorStop(.64,'#0001');
    mask.addColorStop(.71,'#0007');
    mask.addColorStop(.82,'#000e');
    mask.addColorStop(1,'#000');
    fringeContext.fillStyle=mask;
    fringeContext.fillRect(-1,-1,2,2);
    fringeContext.restore();
    ctx.drawImage(fringeCanvas,0,0,fringeCanvas.width,fringeCanvas.height,0,0,fringeCanvas.width/dpr,fringeCanvas.height/dpr);
  }
  function draw(seconds) {
    if (still()) return;
    width = canvas.clientWidth;
    height = canvas.clientHeight;
    if (!width || !height) return;
    const dpr = Math.min(1.6,devicePixelRatio || 1);
    const w = Math.round(width*dpr), h = Math.round(height*dpr);
    if(canvas.width!==w || canvas.height!==h){
      canvas.width=w;
      canvas.height=h;
    }
    if (bloom && (bloomCanvas.width!==w || bloomCanvas.height!==h)) {
      bloomCanvas.width=w;
      bloomCanvas.height=h;
    }
    if (bloom) {
      bloom.setTransform(dpr,0,0,dpr,0,0);
      bloom.clearRect(0,0,width,height);
    }
    if (fringeContext) {
      if (fringeCanvas.width!==w || fringeCanvas.height!==h) {
        fringeCanvas.width=w;
        fringeCanvas.height=h;
      }
      fringeContext.setTransform(dpr,0,0,dpr,0,0);
      fringeContext.clearRect(0,0,width,height);
    }
    ctx.setTransform(dpr,0,0,dpr,0,0);
    ctx.clearRect(0,0,width,height);
    unit = Math.min(width,height)*(variant==='threshold' ? .27 : .224);
    t=seconds;
    faces=[];
    model();
    faces.sort((a,b)=>a.depth-b.depth).forEach(face=>{
      drawFace(face);
      if (variant==='threshold' && face.bevel) drawBevelLighting(face);
    });
    if (fringeContext) compositeFringe(dpr);
    if (bloom) {
      ctx.save();
      ctx.globalCompositeOperation='screen';
      const fade=ctx.globalAlpha;
      ctx.filter=`blur(${6*dpr}px)`;
      ctx.globalAlpha=fade*.86;
      ctx.drawImage(bloomCanvas,0,0,width,height);
      ctx.filter=`blur(${19*dpr}px)`;
      ctx.globalAlpha=fade*.54;
      ctx.drawImage(bloomCanvas,0,0,width,height);
      ctx.restore();
    }
    if (paintLens) paintLens(kickLight,cameraEye,width,height,dpr,ctx.globalAlpha);
    ctx.globalAlpha = 1;
    scene.dataset.live = '';
  }

  function tick(now) {
    if (!lastTime) lastTime = now;
    if(now-lastTime>=28){
      elapsed += Math.min(.065,(now-lastTime)/1000);
      lastTime = now;
      draw(elapsed);
    }
    if (!still()) frame=requestAnimationFrame(tick);
  }
  function sync() {
    cancelAnimationFrame(frame);
    lastTime=0;
    draw(motion.matches ? 0 : elapsed);
    if(visible && !motion.matches && !document.hidden && !still()) frame=requestAnimationFrame(tick);
  }
  const resized = new ResizeObserver(()=>draw(motion.matches ? 0 : elapsed));
  resized.observe(canvas);
  const seen = new IntersectionObserver(([entry])=>{visible=entry.isIntersecting;sync();});
  seen.observe(canvas);
  motion.addEventListener('change',sync);
  document.addEventListener('visibilitychange',sync);
  sync();
  return () => {
    cancelAnimationFrame(frame);
    resized.disconnect();
    seen.disconnect();
    motion.removeEventListener('change',sync);
    document.removeEventListener('visibilitychange',sync);
  };
}

// The lens pass of the landing hero (conductor#46), as the live site runs it: dendral/conductor-landing-site
// public/anamorphic-lens.js (commit f95bc3b). One change: it is an ES module that exports createAnamorphicLens for
// hero-motion.js, so app.js bundles it and the design test/visual/designs/landing.html loads the same file.
// Paraxial model of a two-surface cylindrical element. The ghost follows the
// transmit, reflect, reflect, transmit path to the sensor, in millimeters.
export function createAnamorphicLens(canvas) {
  const output = canvas.getContext('2d');
  if (!output) return null;
  const sensor = document.createElement('canvas');
  const film = sensor.getContext('2d');
  if (!film) return null;

  const thickness = 8;
  const backFocus = 34;
  const aperture = 4.8;
  const sensorHeight = 18;
  const wavelengths = [1.557,1.559,1.561];
  const axis = {x:[27,-50],y:[300,-260]};
  let pixels;
  let exposure;
  let diffusion;
  let lit = false;

  function ghostRay(pupil,slope,[front,back],index) {
    let x = pupil;
    let u = (slope-(index-1)*x/front)/index;
    x += u*thickness;
    const rearHit=x;
    u = -u-2*x/back;
    x -= u*thickness;
    const frontHit=x;
    u = -u-2*x/front;
    x += u*thickness;
    const exitHit=x;
    u = index*u+(index-1)*x/back;
    return [x+u*backFocus,rearHit,frontHit,exitHit];
  }

  // First-order optics are linear. Transfer the ray basis once, then sample
  // the pupil and the finite emitter without retracing identical surfaces.
  const channels = wavelengths.map(index => ({
    x:[ghostRay(1,0,axis.x,index),ghostRay(0,1,axis.x,index)],
    y:[ghostRay(1,0,axis.y,index),ghostRay(0,1,axis.y,index)],
    reflectance:Math.pow((index-1)/(index+1),4),
  }));
  const rays=[];
  for (let j=0;j<30;j++) {
    for (let i=0;i<138;i++) {
      const stratum=((j+.5)*.61803398875+i*.41421356237)%1;
      const px=((i+stratum)/138*2-1)*aperture;
      const py=((j+.5)/30*2-1)*aperture;
      const pupil=(px*px+py*py)/(aperture*aperture);
      if (pupil>=1) continue;
      const jitter=(i*73+j*31)%197/197-.5;
      const blur=(i*37+j*61)%191/191-.5;
      rays.push([px,py,jitter*.019,blur*.007,Math.pow(1-pupil,.86)]);
    }
  }

  function splat(x,y,band,power) {
    const left=Math.floor(x),top=Math.floor(y);
    if (left<0 || top<0 || left+1>=sensor.width || top+1>=sensor.height) return;
    const dx=x-left,dy=y-top;
    const stride=sensor.width*3;
    const i=(top*sensor.width+left)*3+band;
    exposure[i]+=power*(1-dx)*(1-dy);
    exposure[i+3]+=power*dx*(1-dy);
    exposure[i+stride]+=power*(1-dx)*dy;
    exposure[i+stride+3]+=power*dx*dy;
  }

  function softenVertically(source,target,radius) {
    const row=sensor.width*3;
    const weight=1/(radius*2+1);
    for (let column=0;column<row;column++) {
      let sum=0;
      for (let y=0;y<Math.min(radius,sensor.height);y++) sum+=source[y*row+column];
      for (let y=0;y<sensor.height;y++) {
        if (y+radius<sensor.height) sum+=source[(y+radius)*row+column];
        if (y>radius) sum-=source[(y-radius-1)*row+column];
        target[y*row+column]=Math.max(0,sum)*weight;
      }
    }
  }

  return function paint({position,aim,power},camera,width,height,dpr,fade) {
    const w=Math.round(width*dpr),h=Math.round(height*dpr);
    if (!pixels || canvas.width!==w || canvas.height!==h) {
      canvas.width=w;
      canvas.height=h;
      sensor.width=Math.min(520,w);
      sensor.height=Math.max(1,Math.round(sensor.width*h/w));
      pixels=film.createImageData(sensor.width,sensor.height);
      exposure=new Float32Array(sensor.width*sensor.height*3);
      diffusion=new Float32Array(exposure.length);
    }
    output.clearRect(0,0,w,h);
    lit=false;
    const dx=camera[0]-position[0],dy=camera[1]-position[1],dz=camera[2]-position[2];
    const distance=Math.hypot(dx,dy,dz);
    const alignment=(dx*aim[0]+dy*aim[1]+dz*aim[2])/distance;
    const beam=Math.exp(-(1-alignment)*650)*power*fade/(distance*distance);
    if (beam<.001) return;
    exposure.fill(0);
    const scale=sensor.height/sensorHeight;
    const midX=sensor.width*.5,midY=sensor.height*.5;
    const ux=dx/dz,uy=dy/dz;
    // The off-axis beam shifts across the pupil. Give the ghost a bright
    // core through that part of the pupil and a weaker scattered tail.
    const pupilCenter=-aperture*.78*Math.tanh(ux*5.2);
    const coreWidth=1.08;
    const clearRadius=6.1*6.1;

    for (let band=0;band<channels.length;band++) {
      const {x,y,reflectance}=channels[band];
      const gain=beam*reflectance*6400;
      for (const [px,py,ax,ay,weight] of rays) {
        const tx=ux+ax,ty=uy+ay;
        let clear=true;
        for (let surface=1;surface<=3;surface++) {
          const sx=px*x[0][surface]+tx*x[1][surface];
          const sy=py*y[0][surface]+ty*y[1][surface];
          if (sx*sx+sy*sy>clearRadius) { clear=false; break; }
        }
        if (!clear) continue;
        const xFilm=px*x[0][0]+tx*x[1][0];
        const yFilm=py*y[0][0]+ty*y[1][0];
        const offset=(px-pupilCenter)/coreWidth;
        const transmission=.075+.925*Math.exp(-.5*offset*offset);
        splat(midX-xFilm*scale,midY+yFilm*scale,band,gain*weight*transmission);
      }
    }

    // Three vertical box convolutions approximate a Gaussian with no hard
    // edge. Diffuse the linear light before tone mapping to lower the peak.
    const verticalRadius=Math.max(1,Math.round(sensor.height*.115));
    softenVertically(exposure,diffusion,verticalRadius);
    softenVertically(diffusion,exposure,verticalRadius);
    softenVertically(exposure,diffusion,verticalRadius);

    // Reconstruct the sparse ray samples horizontally before tone mapping.
    const radius=7;
    const stride=sensor.width;
    for (let y=0;y<sensor.height;y++) {
      const row=y*stride;
      let red=0,green=0,blue=0;
      for (let x=0;x<radius;x++) {
        const i=(row+x)*3;
        red+=diffusion[i]; green+=diffusion[i+1]; blue+=diffusion[i+2];
      }
      for (let x=0;x<stride;x++) {
        if (x+radius<stride) {
          const incoming=(row+x+radius)*3;
          red+=diffusion[incoming]; green+=diffusion[incoming+1]; blue+=diffusion[incoming+2];
        }
        if (x>radius) {
          const outgoing=(row+x-radius-1)*3;
          red-=diffusion[outgoing]; green-=diffusion[outgoing+1]; blue-=diffusion[outgoing+2];
        }
        const count=Math.min(x+radius,stride-1)-Math.max(x-radius,0)+1;
        const r=red*.71/count,g=green*.87/count,b=blue/count;
        const peak=Math.max(r,g,b);
        const pixel=(row+x)*4;
        if (peak<.0001) { pixels.data[pixel+3]=0; continue; }
        lit=true;
        pixels.data[pixel]=255*r/peak;
        pixels.data[pixel+1]=255*g/peak;
        pixels.data[pixel+2]=255*b/peak;
        pixels.data[pixel+3]=255*(1-Math.exp(-peak*7.6));
      }
    }
    if (!lit) return;
    film.putImageData(pixels,0,0);
    output.save();
    output.globalCompositeOperation='screen';
    output.filter=`blur(${3*dpr}px)`;
    output.globalAlpha=.78;
    output.drawImage(sensor,0,0,w,h);
    output.restore();
  };
}

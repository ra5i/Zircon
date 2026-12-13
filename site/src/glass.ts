const VS = "attribute vec2 p;varying vec2 v;void main(){v=p*.5+.5;gl_Position=vec4(p,0.,1.);}";
const FS = `precision highp float;
varying vec2 v;
uniform sampler2D tex;
uniform vec2 res;
uniform float px,lift,clear;
uniform vec4 a;
float sb(vec2 p, vec4 s){float r=min(s.z,s.w);vec2 q=abs(p-s.xy)-s.zw+r;return length(max(q,0.))+min(max(q.x,q.y),0.)-r;}
float map(vec2 p){return sb(p,a);}
vec3 at(vec2 p){return texture2D(tex,p/res).rgb;}
void main(){
  vec2 p=vec2(v.x,1.-v.y)*res;
  float d=map(p);
  vec3 col=at(p);
  float edge=smoothstep(0.,7.*px,min(min(p.x,res.x-p.x),min(p.y,res.y-p.y)));
  col*=1.-.16*lift*edge*exp(-max(map(p-vec2(0.,4.*px)),0.)/(6.*px))*step(0.,d);
  if(d<1.){
    vec2 e=vec2(px,0.);
    vec2 n=normalize(vec2(map(p+e.xy)-map(p-e.xy),map(p+e.yx)-map(p-e.yx))+1e-5);
    float B=12.*px;
    float t=clamp(1.+d/B,0.,1.);
    float bend=(1.-sqrt(max(1.-t*t,0.)))*B*lift;
    vec2 q=a.xy+(p-a.xy)/(1.+.1*lift)-n*bend;
    vec2 ab=n*bend*.06;
    vec3 g=vec3(at(q-ab).r,at(q).g,at(q+ab).b);
    float light=dot(n,normalize(vec2(-.45,-.9)));
    float soft=smoothstep(-7.*px,0.,d);
    g+=soft*soft*(pow(max(light,0.),2.)*.2+pow(max(-light,0.),2.)*.12)*(.35+.65*lift);
    g+=.035*lift;
    col=mix(g,col,smoothstep(-px,px,d));
  }
  float on=mix(1.,(1.-smoothstep(-px,px,d))*smoothstep(0.,.25,lift),clear);
  gl_FragColor=vec4(col*on,on);
}`;

const SEG = FS
  .replace("float sb(", "uniform vec4 pill,track;uniform vec3 cbg,ctrack,cpill,cfg,cdim;\nfloat sb(")
  .replace("vec3 at(vec2 p){return texture2D(tex,p/res).rgb;}", `vec3 at(vec2 p){
  vec3 c=mix(cbg,ctrack,clamp(.5-sb(p,track)/px,0.,1.));
  c=mix(c,cpill,clamp(.5-sb(p,pill)/px,0.,1.)*(1.-lift));
  float over=smoothstep(6.*px,-6.*px,abs(p.x-pill.x)-pill.z);
  return mix(c,mix(cdim,cfg,over),texture2D(tex,p/res).r);
}`)
  .replace("float bend=(1.-sqrt(max(1.-t*t,0.)))*B*lift;", "float bend=(1.-sqrt(max(1.-t*t,0.)))*B*max(lift,.55);")
  .replace("/(1.+.1*lift)-n*bend", "/(1.06+.08*lift)-n*bend")
  .replace("*(.35+.65*lift);", "*(1.5+.6*lift);\n    g+=smoothstep(-2.5*px,-.5*px,d)*(.1+.3*pow(abs(light),3.))+.05*smoothstep(.2,1.,-(p.y-a.y)/a.w);")
  .replace("vec2 ab=n*bend*.06;", "vec2 ab=n*bend*.16;")
  .replace("float B=12.*px;", "float B=15.*px;")
  .replace("float on=", `float dt=sb(p,track);
  float rim=smoothstep(-6.*px,0.,dt)*step(dt,0.)*step(0.,d);
  col+=rim*rim*(p.y<track.y?.11:.06);
  float on=`);

function build(cv: HTMLCanvasElement, fs: string, hollow: boolean) {
  const gl = cv.getContext("webgl", { antialias: false, alpha: hollow, premultipliedAlpha: true, powerPreference: "low-power" });
  if (!gl) return null;
  const mk = (type: number, src: string) => {
    const s = gl.createShader(type)!;
    gl.shaderSource(s, src);
    gl.compileShader(s);
    return s;
  };
  const pg = gl.createProgram()!;
  gl.attachShader(pg, mk(gl.VERTEX_SHADER, VS));
  gl.attachShader(pg, mk(gl.FRAGMENT_SHADER, fs));
  gl.linkProgram(pg);
  if (!gl.getProgramParameter(pg, gl.LINK_STATUS)) return null;
  gl.useProgram(pg);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const loc = gl.getAttribLocation(pg, "p");
  gl.enableVertexAttribArray(loc);
  gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
  gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
  for (const [n, val] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR]])
    gl.texParameteri(gl.TEXTURE_2D, n, val);
  const u = (n: string) => gl.getUniformLocation(pg, n);
  gl.uniform1f(u("clear"), hollow ? 1 : 0);
  return { gl, u };
}

export function glass(cv: HTMLCanvasElement, hollow = false) {
  const made = build(cv, FS, hollow);
  if (!made) return null;
  const { gl, u } = made;
  const res = u("res"), px = u("px"), lift = u("lift"), a = u("a");
  return (scene: HTMLCanvasElement, one: number[], up: number, dpr: number) => {
    gl.viewport(0, 0, cv.width, cv.height);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, scene);
    gl.uniform2f(res, cv.width, cv.height);
    gl.uniform1f(px, dpr);
    gl.uniform1f(lift, up);
    gl.uniform4fv(a, one);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
}

export function seg(cv: HTMLCanvasElement) {
  const made = build(cv, SEG, false);
  if (!made) return null;
  const { gl, u } = made;
  const res = u("res"), px = u("px"), lift = u("lift"), a = u("a"), pill = u("pill"), track = u("track");
  const tint = ["cbg", "ctrack", "cpill", "cfg", "cdim"].map(u);
  return {
    text(mask: HTMLCanvasElement) {
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, mask);
    },
    look(colors: number[][], box: number[], dpr: number) {
      gl.viewport(0, 0, cv.width, cv.height);
      gl.uniform2f(res, cv.width, cv.height);
      gl.uniform1f(px, dpr);
      gl.uniform4fv(track, box);
      colors.forEach((c, i) => gl.uniform3f(tint[i], c[0] / 255, c[1] / 255, c[2] / 255));
    },
    draw(lens: number[], flat: number[], up: number) {
      gl.uniform1f(lift, up);
      gl.uniform4fv(a, lens);
      gl.uniform4fv(pill, flat);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    },
  };
}

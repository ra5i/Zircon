const VS = "attribute vec2 p;varying vec2 v;void main(){v=p*.5+.5;gl_Position=vec4(p,0.,1.);}";
const FS = `precision highp float;
varying vec2 v;
uniform sampler2D tex;
uniform vec2 res;
uniform float px;
uniform vec4 box[4];
uniform float rad[4];
float sb(vec2 p, vec4 b, float r){vec2 q=abs(p-b.xy)-b.zw+r;return length(max(q,0.))+min(max(q.x,q.y),0.)-r;}
float smin(float a,float b,float k){float h=clamp(.5+.5*(b-a)/k,0.,1.);return mix(b,a,h)-k*h*(1.-h);}
float map(vec2 p){float d=sb(p,box[0],rad[0]);d=smin(d,sb(p,box[1],rad[1]),54.*px);d=smin(d,sb(p,box[2],rad[2]),54.*px);d=smin(d,sb(p,box[3],rad[3]),54.*px);return d;}
vec3 at(vec2 p){vec2 u=p/res;return texture2D(tex,vec2(u.x,u.y)).rgb;}
vec3 soft(vec2 p,float r){return (at(p)*2.+at(p+vec2(r,r))+at(p+vec2(-r,r))+at(p+vec2(r,-r))+at(p+vec2(-r,-r)))/6.;}
void main(){
  vec2 p=vec2(v.x,1.-v.y)*res;
  float d=map(p);
  vec3 base=at(p);
  float sh=exp(-max(map(p-vec2(0.,12.*px)),0.)/(22.*px));
  vec3 col=base*(1.-.28*sh);
  if(d<1.5){
    vec2 e=vec2(1.5*px,0.);
    vec2 n=normalize(vec2(map(p+e.xy)-map(p-e.xy),map(p+e.yx)-map(p-e.yx))+1e-5);
    float B=30.*px;
    for(int i=0;i<4;i++){if(sb(p,box[i],rad[i])<8.*px)B=clamp(min(box[i].z,box[i].w)*.36,14.*px,40.*px);}
    float t=clamp(1.+d/B,0.,1.);
    float bend=(1.-sqrt(max(1.-t*t,0.)))*B*.85;
    vec2 q=p-n*bend;
    float blur=1.2*px*(1.-t);
    vec3 g=vec3(soft(q-n*bend*.045,blur).r,soft(q,blur).g,soft(q+n*bend*.045,blur).b);
    g=mix(g,vec3(1.),.06+.04*t);
    float light=dot(n,normalize(vec2(-.55,-.83)));
    float rim=smoothstep(-2.4*px,-.4*px,d);
    g+=rim*(.06+.72*pow(abs(light),3.));
    g+=pow(t,5.)*.16*max(light,0.)+pow(t,3.)*.04;
    col=mix(g,col,smoothstep(-.8,.8,d));
  }
  gl_FragColor=vec4(col,1.);
}`;

export function glass(cv: HTMLCanvasElement) {
  const gl = cv.getContext("webgl", { antialias: false, alpha: false, powerPreference: "low-power" });
  if (!gl) return null;
  const mk = (type: number, src: string) => {
    const s = gl.createShader(type)!;
    gl.shaderSource(s, src);
    gl.compileShader(s);
    return s;
  };
  const pg = gl.createProgram()!;
  gl.attachShader(pg, mk(gl.VERTEX_SHADER, VS));
  gl.attachShader(pg, mk(gl.FRAGMENT_SHADER, FS));
  gl.linkProgram(pg);
  if (!gl.getProgramParameter(pg, gl.LINK_STATUS)) return null;
  gl.useProgram(pg);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const loc = gl.getAttribLocation(pg, "p");
  gl.enableVertexAttribArray(loc);
  gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
  gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
  for (const [k, val] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR]])
    gl.texParameteri(gl.TEXTURE_2D, k, val);
  const u = (n: string) => gl.getUniformLocation(pg, n);
  const res = u("res"), px = u("px"), box = u("box"), rad = u("rad");
  return (scene: HTMLCanvasElement, boxes: Float32Array, radii: Float32Array, dpr: number) => {
    gl.viewport(0, 0, cv.width, cv.height);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, scene);
    gl.uniform2f(res, cv.width, cv.height);
    gl.uniform1f(px, dpr);
    gl.uniform4fv(box, boxes);
    gl.uniform1fv(rad, radii);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
}

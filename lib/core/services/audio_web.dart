import 'dart:js_interop';

@JS('eval')
external JSAny? _jsEval(JSString code);

/// Synthesizes Web Audio API sine wave tone via JS AudioContext in modern browsers.
void playWebTone(double frequency, int durationMs) {
  try {
    _jsEval('''
      (function() {
        try {
          window._athAudioCtx = window._athAudioCtx || new (window.AudioContext || window.webkitAudioContext)();
          var ctx = window._athAudioCtx;
          if (ctx.state === 'suspended') {
            ctx.resume();
          }
          var osc = ctx.createOscillator();
          var gain = ctx.createGain();
          osc.type = 'sine';
          osc.frequency.setValueAtTime($frequency, ctx.currentTime);
          gain.gain.setValueAtTime(0.01, ctx.currentTime);
          gain.gain.exponentialRampToValueAtTime(0.3, ctx.currentTime + 0.008);
          gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + ($durationMs / 1000.0));
          osc.connect(gain);
          gain.connect(ctx.destination);
          osc.start();
          osc.stop(ctx.currentTime + ($durationMs / 1000.0));
        } catch(e) {}
      })();
    '''.toJS);
  } catch (_) {}
}

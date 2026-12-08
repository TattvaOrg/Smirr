package main

import (
	"encoding/binary"
	"fmt"
	"math"
	"math/cmplx"
	"math/rand"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

const soundSR = 48000

func nextPow2(n int) int {
	p := 1
	for p < n {
		p <<= 1
	}
	return p
}

// fft performs an in-place radix-2 Cooley-Tukey FFT (inverse=true scales by 1/N).
func fft(a []complex128, inverse bool) {
	n := len(a)
	for i, j := 1, 0; i < n; i++ {
		bit := n >> 1
		for ; j&bit != 0; bit >>= 1 {
			j ^= bit
		}
		j ^= bit
		if i < j {
			a[i], a[j] = a[j], a[i]
		}
	}
	for l := 2; l <= n; l <<= 1 {
		ang := 2 * math.Pi / float64(l)
		if !inverse {
			ang = -ang
		}
		wlen := cmplx.Rect(1, ang)
		for i := 0; i < n; i += l {
			w := complex(1, 0)
			half := l >> 1
			for j := 0; j < half; j++ {
				u := a[i+j]
				v := a[i+j+half] * w
				a[i+j] = u + v
				a[i+j+half] = u - v
				w *= wlen
			}
		}
	}
	if inverse {
		invN := 1.0 / float64(n)
		for i := range a {
			a[i] *= complex(invN, 0)
		}
	}
}

func toComplexPadded(x []float64, m int) []complex128 {
	out := make([]complex128, m)
	for i := 0; i < len(x) && i < m; i++ {
		out[i] = complex(x[i], 0)
	}
	return out
}

func tAxis(sec float64) []float64 {
	n := int(soundSR * sec)
	t := make([]float64, n)
	for i := 0; i < n; i++ {
		t[i] = float64(i) / soundSR
	}
	return t
}

func envSample(t, attack, decay, curve float64) float64 {
	if attack < 1e-5 {
		attack = 1e-5
	}
	a := t / attack
	if a < 0 {
		a = 0
	} else if a > 1 {
		a = 1
	}
	a = 0.5 - 0.5*math.Cos(math.Pi*a)
	return a * math.Exp(-math.Pow(t/decay, curve))
}

func lowpass(x []float64, cutoff, slope float64) []float64 {
	n := len(x)
	if n == 0 {
		return nil
	}
	if cutoff < 1.0 {
		cutoff = 1.0
	}
	m := nextPow2(n)
	f := toComplexPadded(x, m)
	fft(f, false)
	for k := 0; k < m; k++ {
		bin := k
		if k > m/2 {
			bin = m - k
		}
		freq := float64(bin) * soundSR / float64(m)
		g := 1.0 / (1.0 + math.Pow(freq/cutoff, 2.0*slope))
		f[k] *= complex(g, 0)
	}
	fft(f, true)
	out := make([]float64, n)
	for i := 0; i < n; i++ {
		out[i] = real(f[i])
	}
	return out
}

func bandpassNoise(rng *rand.Rand, n int, lo, hi float64) []float64 {
	if n <= 0 {
		return nil
	}
	m := nextPow2(n)
	f := make([]complex128, m)
	for i := 0; i < n; i++ {
		f[i] = complex(rng.NormFloat64(), 0)
	}
	fft(f, false)
	for k := 0; k < m; k++ {
		bin := k
		if k > m/2 {
			bin = m - k
		}
		freq := float64(bin) * soundSR / float64(m)
		if freq < lo || freq > hi {
			f[k] = 0
		}
	}
	fft(f, true)
	out := make([]float64, n)
	for i := 0; i < n; i++ {
		out[i] = real(f[i])
	}
	return out
}

func glide(f0, f1 float64, t []float64, k float64) []float64 {
	out := make([]float64, len(t))
	phase := 0.0
	for i, tv := range t {
		freq := f1 + (f0-f1)*math.Exp(-tv*k)
		phase += freq / soundSR
		out[i] = math.Sin(2 * math.Pi * phase)
	}
	return out
}

func bell(t []float64, f0 float64, ratios, amps, decays []float64, attack float64) []float64 {
	s := make([]float64, len(t))
	for idx := range ratios {
		r, a, d := ratios[idx], amps[idx], decays[idx]
		for i, tv := range t {
			s[i] += a * math.Sin(2*math.Pi*f0*r*tv) * envSample(tv, attack, d, 1.6)
		}
	}
	return s
}

func maxAbs(x []float64) float64 {
	m := 0.0
	for _, v := range x {
		if av := math.Abs(v); av > m {
			m = av
		}
	}
	return m
}

func verb(rng *rand.Rand, x []float64, sec, mix, cutoff float64) []float64 {
	n := int(soundSR * sec)
	ir := make([]float64, n)
	for i := 0; i < n; i++ {
		u := 0.0
		if n > 1 {
			u = 6.0 * float64(i) / float64(n-1)
		}
		ir[i] = rng.NormFloat64() * math.Exp(-u)
	}
	ir = lowpass(ir, cutoff, 1.0)
	if pk := maxAbs(ir); pk > 0 {
		for i := range ir {
			ir[i] /= pk
		}
	}
	total := len(x) + n
	m := nextPow2(total)
	fx := toComplexPadded(x, m)
	fir := toComplexPadded(ir, m)
	fft(fx, false)
	fft(fir, false)
	for i := 0; i < m; i++ {
		fx[i] *= fir[i]
	}
	fft(fx, true)
	wet := make([]float64, total)
	for i := 0; i < total; i++ {
		wet[i] = real(fx[i])
	}
	if pk := maxAbs(wet); pk > 0 {
		for i := range wet {
			wet[i] /= pk
		}
	}
	out := make([]float64, total)
	for i := 0; i < total; i++ {
		dry := 0.0
		if i < len(x) {
			dry = x[i]
		}
		out[i] = (1-mix)*dry + mix*wet[i]
	}
	return out
}

func finishSound(x []float64, peakDB float64) []float64 {
	n := int(soundSR * 0.05)
	if n > 0 && len(x) > n {
		start := len(x) - n
		for i := 0; i < n; i++ {
			fade := 1.0 - float64(i)/float64(n-1)
			x[start+i] *= fade * fade
		}
	}
	mean := 0.0
	for _, v := range x {
		mean += v
	}
	if len(x) > 0 {
		mean /= float64(len(x))
	}
	for i := range x {
		x[i] -= mean
	}
	pk := maxAbs(x)
	if pk == 0 {
		pk = 1.0
	}
	scale := math.Pow(10, peakDB/20.0) / pk
	for i := range x {
		x[i] *= scale
	}
	return x
}

func writeWAV(outDir, name string, x []float64) error {
	if err := os.MkdirAll(outDir, 0o755); err != nil {
		return err
	}
	dataSize := len(x) * 2
	buf := make([]byte, 44+dataSize)
	copy(buf[0:4], "RIFF")
	binary.LittleEndian.PutUint32(buf[4:8], uint32(36+dataSize))
	copy(buf[8:12], "WAVE")
	copy(buf[12:16], "fmt ")
	binary.LittleEndian.PutUint32(buf[16:20], 16)
	binary.LittleEndian.PutUint16(buf[20:22], 1)
	binary.LittleEndian.PutUint16(buf[22:24], 1)
	binary.LittleEndian.PutUint32(buf[24:28], soundSR)
	binary.LittleEndian.PutUint32(buf[28:32], soundSR*2)
	binary.LittleEndian.PutUint16(buf[32:34], 2)
	binary.LittleEndian.PutUint16(buf[34:36], 16)
	copy(buf[36:40], "data")
	binary.LittleEndian.PutUint32(buf[40:44], uint32(dataSize))
	for i, v := range x {
		if v < -1 {
			v = -1
		} else if v > 1 {
			v = 1
		}
		binary.LittleEndian.PutUint16(buf[44+i*2:46+i*2], uint16(int16(v*32767)))
	}
	return os.WriteFile(filepath.Join(outDir, name+".wav"), buf, 0o644)
}

func shutterClick(rng *rand.Rand, sec, lo, hi, body float64) []float64 {
	t := tAxis(sec)
	x := lowpass(bandpassNoise(rng, len(t), lo, hi), 1800, 1.0)
	for i, tv := range t {
		x[i] = x[i]*envSample(tv, 0.002, 0.03, 1.6) + 0.7*math.Sin(2*math.Pi*body*tv)*envSample(tv, 0.004, 0.045, 1.6)
	}
	return x
}

func marimbaNote(f, sec float64) []float64 {
	t := tAxis(sec)
	x := bell(t, f, []float64{1.0, 3.94, 9.2}, []float64{1.0, 0.18, 0.03}, []float64{0.34, 0.09, 0.03}, 0.006)
	return lowpass(x, 2600, 1.2)
}

func cmdMakeSounds(outDir string) int {
	if outDir == "" {
		p := resolvePaths()
		outDir = filepath.Join(p.dataHome, "sounds", "dew")
	}
	rng := rand.New(rand.NewSource(7))

	// pop
	t := tAxis(0.26)
	g1 := glide(520, 165, t, 26)
	g2 := glide(260, 110, t, 18)
	n1 := lowpass(bandpassNoise(rng, len(t), 300, 1600), 1100, 1.0)
	pop := make([]float64, len(t))
	for i, tv := range t {
		pop[i] = g1[i]*envSample(tv, 0.007, 0.062, 1.3) + 0.45*g2[i]*envSample(tv, 0.010, 0.11, 1.2) + 0.05*n1[i]*envSample(tv, 0.004, 0.02, 1.6)
	}
	pop = lowpass(pop, 1500, 1.2)
	if err := writeWAV(outDir, "pop", finishSound(verb(rng, pop, 0.14, 0.16, 2600), -9)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	// tink
	t = tAxis(0.28)
	tink := bell(t, 620, []float64{1.0, 2.04, 3.1}, []float64{1.0, 0.30, 0.10}, []float64{0.055, 0.03, 0.018}, 0.004)
	tg := glide(760, 560, t, 40)
	for i, tv := range t {
		tink[i] += 0.3 * tg[i] * envSample(tv, 0.004, 0.04, 1.6)
	}
	tink = lowpass(tink, 2200, 1.3)
	if err := writeWAV(outDir, "tink", finishSound(verb(rng, tink, 0.16, 0.2, 2600), -13)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	// glass
	t = tAxis(2.0)
	glass := bell(t, 784, []float64{1.0, 2.01, 3.01, 4.21}, []float64{1.0, 0.34, 0.14, 0.05}, []float64{0.75, 0.42, 0.22, 0.12}, 0.016)
	gFifth := bell(t, 784*1.5, []float64{1.0, 2.0}, []float64{0.5, 0.14}, []float64{0.5, 0.22}, 0.022)
	gOct := bell(t, 392, []float64{1.0, 2.0}, []float64{1.0, 0.2}, []float64{0.9, 0.4}, 0.03)
	for i := range glass {
		glass[i] += 0.42*gFifth[i] + 0.22*gOct[i]
	}
	glass = lowpass(glass, 3400, 1.1)
	if err := writeWAV(outDir, "glass", finishSound(verb(rng, glass, 0.35, 0.28, 2600), -10)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	// lock
	t = tAxis(0.5)
	lg := glide(190, 72, t, 30)
	ln := lowpass(bandpassNoise(rng, len(t), 200, 1400), 900, 1.0)
	lock := make([]float64, len(t))
	for i, tv := range t {
		lock[i] = lg[i]*envSample(tv, 0.006, 0.13, 1.2) + 0.5*math.Sin(2*math.Pi*96*tv)*envSample(tv, 0.01, 0.2, 1.1) + 0.08*ln[i]*envSample(tv, 0.003, 0.025, 1.6)
	}
	lock = lowpass(lock, 900, 1.4)
	if err := writeWAV(outDir, "lock", finishSound(verb(rng, lock, 0.22, 0.2, 1400), -10)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	// unlock
	t = tAxis(1.1)
	u1 := bell(t, 440, []float64{1.0, 2.0, 3.0}, []float64{1.0, 0.22, 0.06}, []float64{0.34, 0.18, 0.1}, 0.012)
	u2 := bell(t, 659.3, []float64{1.0, 2.0, 3.0}, []float64{0.9, 0.2, 0.05}, []float64{0.46, 0.22, 0.1}, 0.014)
	off := int(soundSR * 0.11)
	for i := off; i < len(u1); i++ {
		u1[i] += u2[i-off]
	}
	u1 = lowpass(u1, 2800, 1.2)
	if err := writeWAV(outDir, "unlock", finishSound(verb(rng, u1, 0.3, 0.26, 2600), -12)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	// shutter
	a := shutterClick(rng, 0.2, 200, 2200, 190)
	b := shutterClick(rng, 0.26, 150, 1800, 140)
	shut := make([]float64, int(soundSR*0.5))
	copy(shut, a)
	so := int(soundSR * 0.12)
	for i := 0; i < len(b) && so+i < len(shut); i++ {
		shut[so+i] += 0.85 * b[i]
	}
	shut = lowpass(shut, 1600, 1.3)
	if err := writeWAV(outDir, "shutter", finishSound(verb(rng, shut, 0.2, 0.2, 1600), -10)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	// charge
	t = tAxis(1.8)
	charge := bell(t, 261.6, []float64{1.0, 2.0, 3.01, 4.0}, []float64{1.0, 0.45, 0.14, 0.05}, []float64{0.8, 0.5, 0.25, 0.12}, 0.02)
	c2 := bell(t, 523.3, []float64{1.0, 2.0}, []float64{0.6, 0.12}, []float64{0.45, 0.2}, 0.03)
	for i := range charge {
		charge[i] += 0.3 * c2[i]
	}
	charge = lowpass(charge, 2600, 1.2)
	if err := writeWAV(outDir, "charge", finishSound(verb(rng, charge, 0.32, 0.26, 2600), -11)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	// trash
	n := int(soundSR * 0.9)
	trash := make([]float64, n)
	for k := 0; k < 55; k++ {
		pos := int(rng.Float64() * 0.6 * soundSR)
		ln := int((0.01 + rng.Float64()*0.035) * soundSR)
		if ln < 2 {
			ln = 2
		}
		seg := lowpass(bandpassNoise(rng, ln, 120, 1200), 800, 1.0)
		amp := 0.3 + rng.Float64()*0.7
		for i := 0; i < ln && pos+i < n; i++ {
			hann := 0.5 * (1 - math.Cos(2*math.Pi*float64(i)/float64(ln-1)))
			trash[pos+i] += seg[i] * hann * amp
		}
	}
	third := n / 3
	for i := 0; i < n; i++ {
		if i < third && third > 1 {
			trash[i] *= 0.5 + 0.5*float64(i)/float64(third-1)
		} else if n-third > 1 {
			trash[i] *= 1.0 - 0.9*float64(i-third)/float64(n-third-1)
		}
	}
	trash = lowpass(trash, 1000, 1.3)
	if err := writeWAV(outDir, "trash", finishSound(verb(rng, trash, 0.25, 0.22, 1200), -13)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	// alarm
	alarm := make([]float64, int(soundSR*2.0))
	for _, note := range []struct{ at, f float64 }{
		{0.00, 659.3}, {0.12, 784.0}, {0.24, 987.8}, {0.36, 784.0},
		{0.72, 659.3}, {0.84, 784.0}, {0.96, 987.8}, {1.08, 1318.5},
	} {
		m := marimbaNote(note.f, 0.9)
		o := int(note.at * soundSR)
		for i := 0; i < len(m) && o+i < len(alarm); i++ {
			alarm[o+i] += m[i]
		}
	}
	if err := writeWAV(outDir, "alarm", finishSound(verb(rng, alarm, 0.3, 0.24, 2600), -9)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	// timer
	tdone := make([]float64, int(soundSR*1.6))
	for _, note := range []struct{ at, f float64 }{
		{0.0, 784.0}, {0.16, 987.8}, {0.32, 1174.7},
	} {
		m := marimbaNote(note.f, 1.1)
		o := int(note.at * soundSR)
		for i := 0; i < len(m) && o+i < len(tdone); i++ {
			tdone[o+i] += m[i]
		}
	}
	if err := writeWAV(outDir, "timer", finishSound(verb(rng, tdone, 0.3, 0.24, 2600), -9)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}

	entries, _ := os.ReadDir(outDir)
	var names []string
	for _, e := range entries {
		if strings.HasSuffix(e.Name(), ".wav") {
			names = append(names, e.Name())
		}
	}
	sort.Strings(names)
	fmt.Printf("wrote %s to %s\n", strings.Join(names, ", "), outDir)
	return 0
}

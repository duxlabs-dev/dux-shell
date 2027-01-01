// Copyright 2021 Google LLC
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//	http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// Changed by Avenge Media LLC from typescript/score/score.ts in
// github.com/material-foundation/material-color-utilities at 5b3618b.

package colorseed

import (
	"cmp"
	"math"
	"slices"

	"github.com/duxlabs-dev/dux-go/material/color"
	"github.com/duxlabs-dev/dux-go/material/num"
)

const (
	targetChroma            = 48.0
	weightProportion        = 0.7
	weightChromaAbove       = 0.3
	weightChromaBelow       = 0.1
	cutoffChroma            = 5.0
	cutoffExcitedProportion = 0.01
)

type weightedColor struct {
	hct    color.Hct
	weight float64
}

type rankedColor struct {
	hct        color.Hct
	proportion float64
	score      float64
}

// rankColors orders colors by how much weight sits near their hue and by their chroma, best first.
// peak is the largest share of the weight any hue has near it.
func rankColors(colors []weightedColor) (ranked []rankedColor, peak float64) {
	var hueWeights [360]float64
	total := 0.0
	for _, c := range colors {
		hueWeights[num.NormalizeDegreeInt(int(c.hct.Hue))] += c.weight
		total += c.weight
	}
	if total == 0 {
		return nil, 0
	}

	var excited [360]float64
	for hue, weight := range hueWeights {
		proportion := weight / total
		for i := hue - 14; i < hue+16; i++ {
			excited[num.NormalizeDegreeInt(i)] += proportion
		}
	}

	ranked = make([]rankedColor, 0, len(colors))
	for _, c := range colors {
		proportion := excited[num.NormalizeDegreeInt(int(math.Round(c.hct.Hue)))]
		chromaWeight := weightChromaAbove
		if c.hct.Chroma < targetChroma {
			chromaWeight = weightChromaBelow
		}
		ranked = append(ranked, rankedColor{
			hct:        c.hct,
			proportion: proportion,
			score:      proportion*100.0*weightProportion + (c.hct.Chroma-targetChroma)*chromaWeight,
		})
	}
	slices.SortStableFunc(ranked, func(a, b rankedColor) int { return cmp.Compare(b.score, a.score) })
	return ranked, slices.Max(excited[:])
}

func (r rankedColor) suitable() bool {
	return r.hct.Chroma >= cutoffChroma && r.proportion > cutoffExcitedProportion
}

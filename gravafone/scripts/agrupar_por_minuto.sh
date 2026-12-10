#!/bin/zsh
# Junta as linhas da transcrição por minuto ([000], [001]...), deixando o texto ~3x mais curto
# para o Claude ler inteiro antes de escrever a ata.
# Uso: agrupar_por_minuto.sh <transcricao.txt> > saida.min.txt
awk 'BEGIN{last=-1} match($0,/^\[[0-9:]+\]/){t=substr($0,2,RLENGTH-2); n=split(t,a,":"); m=(n==3)?a[1]*60+a[2]:a[1]; txt=substr($0,RLENGTH+2); if(m!=last){printf "\n[%03d] ",m; last=m} printf "%s ",txt} END{print ""}' "$1"
